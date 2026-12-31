#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "OK    $1"; }
bad() { fail=$((fail+1)); echo "FAIL  $1"; }
host() { FIRNLIB="$1" "$FIRNC" --profile=app tools/lkpi80211/host.fi -o "$2" > "$2.build" 2>&1; }
if FIRNLIB="$PWD/lib" "$FIRNC" --profile=kernel -c tools/lkpi80211/kcheck.fi -o "$T/kcheck.o" > "$T/kcheck.build" 2>&1; then
    ok "wlan.macplan compiles in profile kernel"
else
    bad "wlan.macplan does not compile in profile kernel"; grep -v '^warning' "$T/kcheck.build" | head -10
fi
if host "$PWD/lib" "$T/host"; then
    "$T/host" > "$T/host.out"; rc=$?
    grep '^FAIL' "$T/host.out" | head -10
    [ "$rc" = 0 ] && ok "host sequences: $(grep '^checks=' "$T/host.out")" || bad "host sequences: $(grep '^checks=' "$T/host.out")"
else
    bad "host build"; grep -v '^warning' "$T/host.build" | head -10
fi
mutant() {
    local name=$1 from=$2 to=$3 lib="$T/m-$1"
    mkdir -p "$lib"; cp -rs "$PWD/lib/." "$lib/"
    rm "$lib/wlan/macplan.fi"
    python3 -I -c 'import sys; s=open(sys.argv[1]).read(); assert sys.argv[2] in s; open(sys.argv[4],"w").write(s.replace(sys.argv[2], sys.argv[3], 1))' \
        lib/wlan/macplan.fi "$from" "$to" "$lib/wlan/macplan.fi" || { bad "mutant $name: pattern missing"; return; }
    if host "$lib" "$T/host-$name" && ! "$T/host-$name" > "$T/host-$name.out" 2>&1; then
        ok "mutant $name rejected ($(grep -c '^FAIL' "$T/host-$name.out") checks red)"
    else
        bad "mutant $name not rejected"
    fi
}
mutant jump "        (*p).sta = (*p).sta - 1" "        (*p).sta = target"
mutant keepkeys "    drop_keys(p)" "    (*p).n = (*p).n"
mutant nochanctx "    emit(p, OP_ADD_CHANCTX, 0)" "    (*p).n = (*p).n"
mutant openauth "        if (*p).rsn && !(*p).ptk { return false }" "        (*p).n = (*p).n"
mutant leaveorder $'    sta_down(p, STA_NOTEXIST)\n    if was_associated { emit(p, OP_VIF_CFG_CHANGED, 0) }' $'    if was_associated { emit(p, OP_VIF_CFG_CHANGED, 0) }\n    sta_down(p, STA_NOTEXIST)'
# The module clock must not depend on the module context: it is also read where none is set.
kclock_ok() {
    local body; body=$(awk '/^fn clock_ns\(\)/,/^}/' "$1")
    grep -q 'modctx.kernel_state()' <<<"$body" && ! grep -q 'modctx.state()' <<<"$body"
}
if kclock_ok kernel/bus/drvhw.fi; then
    ok "kernel clock_ns reads the kernel state, not the bound module context"
else
    bad "kernel clock_ns depends on the bound module context"
fi
sed 's/modctx.kernel_state()/modctx.state()/' kernel/bus/drvhw.fi > "$T/drvhw-bound.fi"
if kclock_ok "$T/drvhw-bound.fi"; then bad "mutant kclock not rejected"; else ok "mutant kclock rejected"; fi
. compat/linuxkpi/flags.sh
. compat/linuxkpi/wifibuild.sh
SHIM=compat/linuxkpi/shim
lkpi_fetch_headers wifi "$T/hdr" && ok "fetch: wifi protocol headers from the pinned tarball, file set sha256 verified" || bad "fetch: wifi protocol headers"
if FIRNLIB="$PWD/lib" "$FIRNC" --profile=app tools/lkpi80211/dump.fi -o "$T/dump" > "$T/dump.build" 2>&1 && "$T/dump" > "$T/ops.txt"; then
    ok "planner dump: $(wc -l < "$T/ops.txt") events"
else
    bad "planner dump"; grep -v '^warning' "$T/dump.build" | head -10
fi
if build_wifi "$SHIM" "$T/wifi" > "$T/wifi.build" 2>&1; then
    ok "wifi shim and fake driver harness build"
    "$T/wifi" < "$T/ops.txt" > "$T/wifi.out"; rc=$?
    grep '^FAIL' "$T/wifi.out" | head -10
    [ "$rc" = 0 ] && ok "fake mac80211 driver: $(grep '^checks=' "$T/wifi.out") $(grep '^applied=' "$T/wifi.out") $(grep '^failures=' "$T/wifi.out")" || bad "fake mac80211 driver run"
else
    bad "wifi build"; head -10 "$T/wifi.build"
fi
if build_wifi_rt "$SHIM" "$T/rt" > "$T/rt.build" 2>&1; then
    "$T/rt" > "$T/rt.out"; rc=$?
    grep '^FAIL' "$T/rt.out" | head -10
    [ "$rc" = 0 ] && ok "shim runtime (dma, pages, work, timers, napi, skb, time, sg, devres, firmware): $(grep '^checks=' "$T/rt.out") $(grep '^failures=' "$T/rt.out")" || bad "shim runtime run"
else
    bad "shim runtime build"; head -10 "$T/rt.build"
fi
if build_heap "$SHIM" "$T/heap" > "$T/heap.build" 2>&1; then
    "$T/heap" > "$T/heap.out"; rc=$?
    grep '^FAIL' "$T/heap.out" | head -10
    [ "$rc" = 0 ] && ok "shim heap (page runs, rx ring footprint, firmware-sized blocks, exhaustion, double free): $(grep '^checks=' "$T/heap.out") $(grep '^failures=' "$T/heap.out")" || bad "shim heap run"
else
    bad "shim heap build"; head -10 "$T/heap.build"
fi
heapmutant() {
    local name=$1 file=$2 from=$3 to=$4 m="$T/hm-$1"
    rm -rf "$m"; cp -r "$SHIM" "$m"
    python3 -I -c 'import sys; s=open(sys.argv[1]).read(); assert sys.argv[2] in s; open(sys.argv[1],"w").write(s.replace(sys.argv[2], sys.argv[3], 1))' \
        "$m/$file" "$from" "$to" || { bad "heap mutant $name: pattern missing"; return; }
    if build_heap "$m" "$T/hm-$name.bin" > "$T/hm-$name.build" 2>&1 && ! "$T/hm-$name.bin" > "$T/hm-$name.out" 2>&1; then
        ok "heap mutant $name rejected ($(grep -c '^FAIL' "$T/hm-$name.out") checks red)"
    else
        bad "heap mutant $name not rejected"
    fi
}
heapmutant padframe src/heap_pages.c "u64 count = (size + FRAME_BYTES - 1) / FRAME_BYTES;" "u64 count = (size + FRAME_BYTES - 1) / FRAME_BYTES + 1;"
heapmutant anyplace src/heap_pages.c "!((a->base / FRAME_BYTES + frame + 1 - count) & (align - 1))" "align"
heapmutant fewarenas src/heap_pages.c "#define PAGE_ARENA_MAX 200" "#define PAGE_ARENA_MAX 2"
heapmutant onepage src/heap_pages.c "for (; wish > count; wish /= 2) {" "for (; wish > count; wish = 0) {"
heapmutant nozero src/heap_pages.c "return memset(ptr, 0, count * FRAME_BYTES);" "return ptr;"
heapmutant wrongneighbour src/heap_blocks.c "		behind->before = size;" "		behind->before = 0;"
heapmutant nomerge src/heap_blocks.c "if (behind && behind->state == FREE)" "if (0)"
heapmutant smallblock src/heap_blocks.c "if (b->size >= need)" "if (b)"
heapmutant linkinside src/kmem_cache.c "(char *)object + cache->size" "(char *)object"
heapmutant freedgone src/kmem_cache.c "cache->keeps_freed = flags & SLAB_TYPESAFE_BY_RCU;" "cache->keeps_freed = false;"
heapmutant keptforever src/kmem_cache.c "		kfree(object);
	kfree(cache);" "		;
	kfree(cache);"
heapmutant leakrelease src/heap_pages.c "k_frames_free(page_arenas[i].base, page_arenas[i].frames);
	page_arena_count = 0;" "page_arena_count = 0;"
RT_MUTANT_SECONDS=120
rtmutant() {
    local name=$1 file=$2 from=$3 to=$4 m="$T/rm-$1"
    rm -rf "$m"; cp -r "$SHIM" "$m"
    python3 -I -c 'import sys; s=open(sys.argv[1]).read(); assert sys.argv[2] in s; open(sys.argv[1],"w").write(s.replace(sys.argv[2], sys.argv[3], 1))' \
        "$m/$file" "$from" "$to" || { bad "runtime mutant $name: pattern missing"; return; }
    # A mutated shim may spin forever instead of failing a check (pageref does); the time limit counts that as rejected.
    if build_wifi_rt "$m" "$T/rtm-$name" > "$T/rtm-$name.build" 2>&1 && ! timeout "$RT_MUTANT_SECONDS" "$T/rtm-$name" > "$T/rtm-$name.out" 2>&1; then
        ok "runtime mutant $name rejected ($(grep -c '^FAIL' "$T/rtm-$name.out") checks red)"
    else
        bad "runtime mutant $name not rejected"
    fi
}
rtmutant sgendmark src/sg.c "unsigned int left = table->orig_nents;" "unsigned int left = (unsigned int)sg_nents(table->sgl);"
rtmutant nestedtime src/time.c "if (!ticks)" "if (!ticks || advancing)"
rtmutant nestedwork src/workqueue.c "if (work_hold || lkpi_flow_is_item())" "if (lkpi_flow_is_item())"
rtmutant itemhold src/workqueue.c "if (work_hold || lkpi_flow_is_item())" "if (work_hold)"
rtmutant virtualwait src/time.c "while (last - start < ns && stalled" "while (0 && last - start < ns && stalled"
rtmutant delayearly src/sched.c "if (time_after(timer->expires, now))" "if (0)"
rtmutant napioff src/wifi_net.c "if (!(napi->state & LKPI_NAPI_ENABLED) || (napi->state & LKPI_NAPI_SCHEDULED))" "if (napi->state & LKPI_NAPI_SCHEDULED)"
rtmutant skbdirty src/wifi_skb.c "skb->in_use = 1;" "skb->in_use = 1; skb->shinfo.nr_frags = 1;"
rtmutant dmaerr src/dma_mem.c "return addr == DMA_MAPPING_ERROR;" "return 0;"
rtmutant pollahead src/time.c "lkpi_time_advance_ns(0);" "lkpi_time_advance_ns(LKPI_NS_PER_JIFFY);"
rtmutant sleepnopoll src/time.c "		service_enabled_irq();
		lkpi_time_sleep_ns(slice);" "		lkpi_time_sleep_ns(slice);"
rtmutant sleepunarmed src/irq.c "if (!slot.used || (active_only && !slot.active))" "if (!slot.used)"
rtmutant sleepstuckactive src/irq.c "			slots[i].active = active;" "			slots[i].active = true;"
rtmutant sleepdefaultactive src/irq.c "slots[i].active = false;
		slots[i].used = true;" "slots[i].active = true;
		slots[i].used = true;"
rtmutant cancelnoop src/workqueue.c "	lkpi_unlink(&work->entry);
	return was_pending;" "	return was_pending;"
rtmutant timeoutnoclamp src/sched.c "timeout > (long)LKPI_WAIT_BUDGET_TICKS ? (long)LKPI_WAIT_BUDGET_TICKS : timeout" "timeout"
rtmutant relaxnopoll src/time.c $'void lkpi_time_poll(void)\n{\n\tmove_clock(0);' $'void lkpi_time_poll(void)\n{'
rtmutant relaxtimers src/time.c $'void lkpi_time_poll(void)\n{\n\tmove_clock(0);' $'void lkpi_time_poll(void)\n{\n\tmove_clock(0);\n\trun_due(false);'
rtmutant delaytimers src/time.c $'wait_real_ns(ns);\n\tmove_clock(ns);' $'wait_real_ns(ns);\n\tmove_clock(ns);\n\trun_due(false);'
rtmutant reschednotimers src/time.c $'move_clock(0);\n\trun_due(false);' 'move_clock(0);'
rtmutant timeoutzero src/sched.c "	while (left > 0 && !lkpi_task_woken)
		left = lkpi_wait_slice(NULL, left);" "	(void)left;"
rtmutant noclock src/time.c "return real > virt ? real : virt;" "return real > virt ? virt : real;"
rtmutant clockzero src/time.c "if (!now || now < kernel_clock_good_ns) {" "if (0) {"
rtmutant attrleak src/dma_mem.c "	(void)attrs;
	dma_free_coherent(dev, size, cpu_addr, handle);" "	(void)attrs;"
rtmutant resourcecut src/dma_mem.c "return (dma_addr_t)phys_addr;" "return (dma_addr_t)(u32)phys_addr;"
rtmutant bootstate src/task.c "enum system_states system_state = SYSTEM_RUNNING;" "enum system_states system_state = SYSTEM_BOOTING;"
rtmutant pageref src/dma_mem.c "if (--head->refcount.counter > 0)" "if (--head->refcount.counter > 5)"
rtmutant sgskip src/sg.c "if ((size_t)skip >= room) {" "if (0) {"
rtmutant fwleak src/firmware.c "k_frames_free(base, frames);
		return -ENOENT;" "return -ENOENT;"
rtmutant devresall src/device.c "if (dev && res->dev != dev) {" "if (0) {"
# Deferred-execution runtime (waitq.c, hrtimer.c, tasklet.c; checks in hosttest/rt_deferred_paths.c).
rtmutant hrtforward src/hrtimer.c "timer->node.expires += interval * overruns;" "timer->node.expires += interval * (overruns - 1);"
rtmutant hrtrelative src/hrtimer.c "(mode & HRTIMER_MODE_REL) ? ktime_get() + tim : tim;" "tim;"
rtmutant hrtcancel src/hrtimer.c $'unqueued. */\n\treturn del_timer(&timer->tick);' $'unqueued. */\n\treturn 0;'
rtmutant hrtrestart src/hrtimer.c $'if (again == HRTIMER_RESTART && !timer_pending(&timer->tick))\n\t\thrtimer_arm(timer);' "(void)again;"
rtmutant hrtselfcancel src/hrtimer.c $'if (timer->running)\n\t\treturn -1;' $'if (0)\n\t\treturn -1;'
rtmutant taskletdisabled src/tasklet.c "if (atomic_read(&t->count))
		return; /* tasklet_enable() queues it again */" "if (0)
		return;"
rtmutant taskletsched src/tasklet.c "	clear_bit(TASKLET_STATE_SCHED, &t->state);
	if (t->use_callback)" "	if (t->use_callback)"
rtmutant taskletkill src/tasklet.c "!atomic_read(&t->count) && cancel_work(&t->run))" "!atomic_read(&t->count) && 0)"
rtmutant wakenomark src/waitq.c "wq_entry->flags |= WQ_FLAG_WOKEN;" "(void)wq_entry;"
rtmutant autoremove src/waitq.c $'if (woken)\n\t\tlist_del_init(&wq_entry->entry);' $'if (0)\n\t\tlist_del_init(&wq_entry->entry);'
rtmutant wakeexclusive src/waitq.c $'if (nr_exclusive && !--nr_exclusive)\n\t\t\tbreak;' $'if (0)\n\t\t\tbreak;'
rtmutant wokenkeep src/waitq.c $'\twq_entry->flags &= ~WQ_FLAG_WOKEN;\n\treturn timeout;' $'\treturn timeout;'
rtmutant bitgiveup src/waitq.c "return test_bit(bit, word) ? -EINTR : 0;" "return 0;"
rtmutant randombelow src/random.c "return product >> 32;" "return product;"
rtmutant rawclock src/time.c $'u64 ktime_get_raw_ns(void)\n{\n\treturn monotonic_ns();' $'u64 ktime_get_raw_ns(void)\n{\n\treturn 0;'
rtmutant msleepint src/time.c $'unsigned long msleep_interruptible(unsigned int msecs)\n{\n\tmsleep(msecs);' $'unsigned long msleep_interruptible(unsigned int msecs)\n{\n\t(void)msecs;'
rtmutant trywait src/sched.c $'bool try_wait_for_completion(struct completion *c)\n{\n\tif (!c->done)\n\t\treturn false;' $'bool try_wait_for_completion(struct completion *c)\n{\n\tif (0)\n\t\treturn false;'
python3 -I tools/lkpi80211/synccheck.py "$SHIM/include/osum/macplan_ops.h" lib/wlan/macplan.fi > "$T/sync.out" 2>&1 && ok "macplan op numbers in the shim header equal lib/wlan/macplan.fi" || { bad "op numbers differ"; head -5 "$T/sync.out"; }
wmutant() {
    local name=$1 file=$2 from=$3 to=$4 m="$T/wm-$1"
    rm -rf "$m"; cp -r "$SHIM" "$m"
    python3 -I -c 'import sys; s=open(sys.argv[1]).read(); assert sys.argv[2] in s; open(sys.argv[1],"w").write(s.replace(sys.argv[2], sys.argv[3], 1))' \
        "$m/src/$file" "$from" "$to" || { bad "shim mutant $name: pattern missing"; return; }
    if build_wifi "$m" "$m/wifi" > "$m/build.txt" 2>&1 && ! "$m/wifi" < "$T/ops.txt" > "$m/out.txt" 2>&1; then
        ok "shim mutant $name rejected ($(grep -c '^FAIL' "$m/out.txt") checks red)"
    else
        bad "shim mutant $name not rejected"
    fi
}
wmutant ophold wifi_dispatch.c "	lkpi_work_hold();
}" "}"
wmutant stepskip wifi_dispatch.c "if (arg != old + 1 && arg + 1 != old)" "if (0)"
wmutant keymap wifi_dispatch.c "arg == MACPLAN_KEY_SET_PAIRWISE || arg == MACPLAN_KEY_DEL_PAIRWISE;" "arg == MACPLAN_KEY_SET_PAIRWISE;"
wmutant qosmap wifi_dispatch.c "changed = BSS_CHANGED_QOS;" "changed = BSS_CHANGED_BSSID;"
wmutant assocflag wifi_dispatch.c "cfg.assoc = w->state.sta_state >= IEEE80211_STA_ASSOC;" "cfg.assoc = 1;"
wmutant acdrop wifi_dispatch.c "0, ac, &params);" "0, 0, &params);"
wmutant noedca wifi_dispatch.c "rc = conf_tx_default(w, ac);" "rc = 0;"
wmutant mgmttxq wifi_txq.c "return ieee80211_hw_check(&w->hw, STA_MMPDU_TXQ) ? MGMT_TID : -1;" "return MGMT_TID;"
wmutant noseq wifi_txq.c "	w->tx_seq += SEQ_CTRL_STEP;" "	(void)w;"
wmutant noassignflag wifi_txq.c "IEEE80211_SKB_CB(skb)->flags |= IEEE80211_TX_CTL_ASSIGN_SEQ;" "(void)skb;"
wmutant seqqos wifi_txq.c "ieee80211_is_ctl(hdr->frame_control) ||
	    ieee80211_is_data_qos(hdr->frame_control))" "ieee80211_is_ctl(hdr->frame_control))"
wmutant skbleak wifi_skb.c "	live--;
	for (i = 0;" "	for (i = 0;"
wmutant doublefree wifi_skb.c "if (!skb->in_use || skb->magic != SKB_MAGIC_LIVE) {" "if (0) {"
wmutant scanguard wifi_upcall.c "if (!w->state.scanning)
		return;" "if (0)
		return;"
wmutant beaconlate wifi_dispatch.c "	w->vif.vif.bss_conf.beacon_int = DEFAULT_BEACON_INT;
	if (w->ops->assign_vif_chanctx)" "	if (w->ops->assign_vif_chanctx)"
wmutant chanorder wifi_dispatch.c "if (!w->state.assigned || w->state.sta_state != IEEE80211_STA_NOTEXIST)" "if (!w->state.assigned)"
wmutant norates wifi_dispatch.c "rates |= BIT(i);" "rates |= 0;"
wmutant nonss wifi_dispatch.c "link->rx_nss = AP_STA_RX_NSS;" "link->rx_nss = 0;"
wmutant nocaps wifi_dispatch.c "	if (old == IEEE80211_STA_AUTH && arg == IEEE80211_STA_ASSOC)
		lkpi_apcaps_apply(w);" "	(void)old;"
wmutant stalecaps wifi_dispatch.c "	memset(&link->ht_cap, 0, sizeof(link->ht_cap));
	memset(&link->vht_cap, 0, sizeof(link->vht_cap));
" ""
wmutant anybssid wifi_apcaps.c "	    !same_addr(mgmt->bssid, w->bssid))" "	    0)"
wmutant norxmask wifi_apcaps.c "ht->mcs.rx_mask[i] &= own->mcs.rx_mask[i];" "(void)own;"
wmutant widebw wifi_apcaps.c "link->bandwidth = IEEE80211_STA_RX_BW_20;" "link->bandwidth = IEEE80211_STA_RX_BW_80;"
wmutant mandatoryonly wifi_apcaps.c "	if (rates)
		link->supp_rates[w->join_band] = rates;" "	(void)rates;"
wmutant vhtzero wifi_apcaps.c "	if (!vht->vht_supported)
		return 0;
" ""
wmutant apnss wifi_apcaps.c "	if (nss)
		link->rx_nss = nss;" "	(void)nss;"
wmutant smpsdrop wifi_apcaps.c "link->smps_mode = smps_of(ht->cap);" "link->smps_mode = smps_of(0xffff);"
wmutant novht wifi_apcaps.c "	if (caps->has_vht && sband->vht_cap.vht_supported)
		fill_vht(link, &caps->vht);" "	(void)fill_vht;"
wmutant legacybss wifi_dispatch.c "if (w->ops->link_info_changed)" "if (0)"
wmutant legacyassoc wifi_dispatch.c "	else if (w->ops->bss_info_changed)
		w->ops->bss_info_changed(&w->hw, &w->vif.vif, &w->vif.vif.bss_conf, BSS_CHANGED_ASSOC);" ""
wmutant nofilter wifi_dispatch.c "if (!w->ops->configure_filter)" "if (1)"
wmutant nomulticast wifi_dispatch.c "multicast = w->ops->prepare_multicast(&w->hw, &w->mc_list);" "multicast = 0;"
wmutant staleplan wifi_restart.c "w->plan_stale = 1;" "w->plan_stale = 0;"
wmutant oprestart wifi_dispatch.c "	lkpi80211_restart_service(hw);
	return lkpi_wifi_op(lkpi_wifi_of(hw), op, arg);" "	return lkpi_wifi_op(lkpi_wifi_of(hw), op, arg);"
wmutant noretry wifi_restart.c "++w->restart_failures < RESTART_ATTEMPTS" "0"
wmutant forgetfirst wifi_restart.c "	rc = lkpi_wifi_op(w, MACPLAN_OP_START, 0);
	forget_objects(w);" "	forget_objects(w);
	rc = lkpi_wifi_op(w, MACPLAN_OP_START, 0);"
wmutant stopfirst wifi_restart.c "	w->state.started = 0;
	rc = lkpi_wifi_op(w, MACPLAN_OP_START, 0);" "	w->ops->stop(&w->hw, false);
	w->state.started = 0;
	rc = lkpi_wifi_op(w, MACPLAN_OP_START, 0);"
wmutant norestartdone wifi_restart.c "	lkpi_wifi_reconfig_complete(w);" "	(void)w;"
wmutant notick wifi_restart.c "	lkpi_time_tick();" "	(void)w;"
wmutant invisiblevif wifi_hw.c "if (w->state.iface || w->in_restart)" "if (w->state.iface)"
wmutant nokeybytes wifi_dispatch.c "memcpy(key->key, stage->key, stage->len);" "(void)stage;"
wmutant nokeyidx wifi_dispatch.c "key->keyidx = stage->keyidx;" "key->keyidx = 1;"
wmutant nostareset wifi_dispatch.c "memset(w->sta.priv, 0, sizeof(w->sta.priv));" "(void)w;"
wmutant notxqreset wifi_dispatch.c "lkpi_txq_reset(w);" "(void)w;"
wmutant noprepare wifi_dispatch.c "scan_prepare_hook(&w->hw, &w->scan.request);" "(void)scan_prepare_hook;"
wmutant prepareguard wifi_dispatch.c "if (scan_prepare_hook && !w->state.chanctx)" "if (scan_prepare_hook)"
wmutant only24ghz wifi_dispatch.c "NL80211_BAND_2GHZ, NL80211_BAND_5GHZ };" "NL80211_BAND_2GHZ };"
wmutant nofcsstrip wifi_upcall.c "skb_trim(skb, skb->len - LKPI_WIFI_FCS_LEN);" "(void)skb;"
wmutant crcpass wifi_upcall.c "(IEEE80211_SKB_RXCB(skb)->flag & (RX_FLAG_FAILED_FCS_CRC | RX_FLAG_FAILED_PLCP_CRC)) != 0" "0"
wmutant anytransmitter wifi_diag.c "same_addr(frame + ADDR2_OFFSET, target_bssid)" "1"
wmutant norearm wifi_diag.c "		sample_used[class] = 0;" "		(void)class;"
wmutant alwaysrearm wifi_diag.c "if (have_target && same_addr(target_bssid, bssid))
		return;" "if (0)
		return;"
wmutant ackalways wifi_upcall.c "(IEEE80211_SKB_CB(skb)->flags & IEEE80211_TX_STAT_ACK) != 0" "1"
wmutant norxstrip wifi_upcall.c "out[1] &= ~(u8)(IEEE80211_FCTL_PROTECTED >> 8);" "(void)out;"
echo "LKPI80211: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
