#ifndef LKPI_LINUX_KERNEL_H
#define LKPI_LINUX_KERNEL_H

#include <linux/types.h>
#include <linux/overflow.h>
#include <linux/limits.h>

/* Real headers (dma-fence.h) name seq_file in a prototype before including anything that declares it. */
struct seq_file;

#define _THIS_IP_ ({ __label__ here; here: (unsigned long)&&here; })

#define static_assert(expr, ...) _Static_assert(expr, "" __VA_ARGS__)
#define __attribute_const__ __attribute__((const))
#define roundup_pow_of_two(n) ((n) <= 1 ? 1UL : 1UL << (64 - __builtin_clzl((unsigned long)(n) - 1)))
#define TRUE 1
#define FALSE 0
/* ceil(log2(n)); a constant expression for constant n (bit-field widths, array sizes). */
#define order_base_2(n) ((n) > 1 ? ilog2((n) - 1) + 1 : 0)
#define ilog2(n) ((n) < 2 ? 0 : 63 - __builtin_clzll((unsigned long long)(n)))
#define IS_ERR_OR_NULL(ptr) (!(ptr) || IS_ERR(ptr))
#define PTR_ERR_OR_ZERO(ptr) (IS_ERR(ptr) ? PTR_ERR(ptr) : 0)
#define abs(x) ({ __typeof__(x) _x = (x); _x < 0 ? -_x : _x; })
#define upper_32_bits(n) ((u32)(((n) >> 16) >> 16))
#define lower_32_bits(n) ((u32)((n) & 0xffffffffU))
#define round_down(x, y) ((x) & ~((__typeof__(x))(y) - 1))
#define __round_mask(x, y) ((__typeof__(x))((y) - 1))
#define round_up(x, y) ((((x) - 1) | __round_mask(x, y)) + 1)
#define roundup(x, y) ((((x) + ((y) - 1)) / (y)) * (y))
#define is_power_of_2(n) ((n) != 0 && (((n) & ((n) - 1)) == 0))
#define rounddown_pow_of_two(n) (1UL << (63 - __builtin_clzl((unsigned long)(n))))
#define HWEIGHT32(w) __builtin_popcount((u32)(w))
#define BUILD_BUG_ON(cond) ((void)sizeof(char[1 - 2 * !!(cond)]))
#define BUILD_BUG_ON_MSG(cond, msg) BUILD_BUG_ON(cond)
#define BUILD_BUG_ON_INVALID(e) ((void)(sizeof((long)(e))))
#define BUILD_BUG_ON_NOT_POWER_OF_2(n) BUILD_BUG_ON(((n) & ((n) - 1)) != 0)
#define __BUILD_BUG_ON_ZERO_MSG(e, msg, ...) ((int)sizeof(struct { _Static_assert(!(e), msg); }))
#define BUILD_BUG_ON_ZERO(e, ...) __BUILD_BUG_ON_ZERO_MSG(e, ##__VA_ARGS__, #e " is true")
#define ____cacheline_aligned __attribute__((aligned(64)))
#define ____cacheline_aligned_in_smp ____cacheline_aligned
#define SMP_CACHE_BYTES 64
#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))
#define min(a, b) ({ __typeof__(a) _a = (a); __typeof__(b) _b = (b); _a < _b ? _a : _b; })
#define max(a, b) ({ __typeof__(a) _a = (a); __typeof__(b) _b = (b); _a > _b ? _a : _b; })
#define container_of(ptr, type, member) \
	((type *)((char *)(ptr) - __builtin_offsetof(type, member)))
#define container_of_const(ptr, type, member) \
	_Generic(ptr, const __typeof__(*(ptr)) *: ((const type *)container_of(ptr, type, member)), \
		 default: ((type *)container_of(ptr, type, member)))
#define likely(x) __builtin_expect(!!(x), 1)
#define unlikely(x) __builtin_expect(!!(x), 0)
#define BIT(n) (1UL << (n))
#define PAGE_SHIFT 12
#define PAGE_SIZE (1UL << PAGE_SHIFT)
#define min_t(t, a, b) ((t)(a) < (t)(b) ? (t)(a) : (t)(b))
#define min_not_zero(a, b) ({ __typeof__(a) _nz_a = (a); __typeof__(b) _nz_b = (b); \
	_nz_a == 0 ? _nz_b : (_nz_b == 0 ? _nz_a : min(_nz_a, _nz_b)); })
#define max_t(t, a, b) ((t)(a) > (t)(b) ? (t)(a) : (t)(b))
/* Upper-case variants stay constant expressions (array sizes). */
/* Upper case: the constant-expression forms, so array sizes may use them. */
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#define MIN_T(t, a, b) ((t)(a) < (t)(b) ? (t)(a) : (t)(b))
#define MAX_T(t, a, b) ((t)(a) > (t)(b) ? (t)(a) : (t)(b))
#define _RET_IP_ ((unsigned long)__builtin_return_address(0))
#define DIV_ROUND_UP(n, d) (((n) + (d) - 1) / (d))
#define DIV_ROUND_UP_ULL(n, d) DIV_ROUND_UP((unsigned long long)(n), (d))
#define DIV_ROUND_CLOSEST(x, divisor) ({ \
	typeof(x) __x = (x); \
	typeof(divisor) __d = (divisor); \
	(((typeof(x))-1) > 0 || ((typeof(divisor))-1) > 0 || (__x) > 0) ? \
		(((__x) + ((__d) / 2)) / (__d)) : \
		(((__x) - ((__d) / 2)) / (__d)); \
})
#define DIV_ROUND_CLOSEST_ULL(x, d) ({ unsigned long long lkpi_x = (x); unsigned long long lkpi_d = (d); (lkpi_x + lkpi_d / 2) / lkpi_d; })
#define DIV_ROUND_DOWN_ULL(x, d) ((unsigned long long)(x) / (d))
#define DIV64_U64_ROUND_UP(ll, d) ({ unsigned long long lkpi_d = (d); ((unsigned long long)(ll) + lkpi_d - 1) / lkpi_d; })
#define DIV64_U64_ROUND_CLOSEST(dividend, divisor) ({ unsigned long long lkpi_d = (divisor); \
	((unsigned long long)(dividend) + lkpi_d / 2) / lkpi_d; })
#define min3(a, b, c) min(min(a, b), c)
#define max3(a, b, c) max(max(a, b), c)
#define abs_diff(a, b) ({ __typeof__(a) lkpi_a = (a); __typeof__(b) lkpi_b = (b); lkpi_a > lkpi_b ? lkpi_a - lkpi_b : lkpi_b - lkpi_a; })
#define mult_frac(x, numer, denom) ({ __typeof__(x) lkpi_q = (x) / (denom); __typeof__(x) lkpi_r = (x) % (denom); \
	lkpi_q * (numer) + lkpi_r * (numer) / (denom); })
#define rounddown(x, y) ({ __typeof__(x) lkpi_x = (x); lkpi_x - (lkpi_x % (y)); })
#define typecheck(type, x) ({ type lkpi_tc_a; __typeof__(x) lkpi_tc_b; (void)(&lkpi_tc_a == &lkpi_tc_b); 1; })
#define clamp_t(t, v, lo, hi) ((t)min_t(t, max_t(t, v, lo), hi))
#define clamp(v, lo, hi) min(max(v, lo), hi)
#define clamp_val(val, lo, hi) clamp_t(typeof(val), val, lo, hi)
#define min_array(array, len) ({ \
	typeof(&(array)[0]) __array = (array); \
	typeof(len) __len = (len); \
	typeof(__array[0] + 0) __element = __array[--__len]; \
	while (__len--) \
		__element = min(__element, __array[__len]); \
	__element; })
#define swap(a, b) do { __typeof__(a) _t = (a); (a) = (b); (b) = _t; } while (0)
#define ALIGN(x, a) (((x) + ((__typeof__(x))(a) - 1)) & ~((__typeof__(x))(a) - 1))
#define ALIGN_DOWN(x, a) ((x) & ~((__typeof__(x))(a) - 1))
#define PTR_ALIGN(p, a) ((__typeof__(p))ALIGN((unsigned long)(p), (a)))
#define U64_C(x) x##ULL
#define IS_ALIGNED(x, a) (((x) & ((__typeof__(x))(a) - 1)) == 0)
static inline s32 sign_extend32(u32 value, int index)
{
	u8 shift = 31 - index;

	return (s32)(value << shift) >> shift;
}
static inline s64 sign_extend64(u64 value, int index)
{
	int shift = 63 - index;

	return (s64)(value << shift) >> shift;
}
#define PAGE_ALIGN(x) ALIGN(x, PAGE_SIZE)

#include <linux/errno.h>

static inline void *ERR_PTR(long error)
{
	return (void *)error;
}

static inline long PTR_ERR(const void *ptr)
{
	return (long)ptr;
}

static inline bool IS_ERR(const void *ptr)
{
	return (unsigned long)ptr >= (unsigned long)-MAX_ERRNO;
}

#define IS_ERR_VALUE(x) ((unsigned long)(void *)(x) >= (unsigned long)-MAX_ERRNO)
#define IOMEM_ERR_PTR(err) ((void __iomem *)ERR_PTR(err))

static inline void *ERR_CAST(const void *ptr)
{
	return (void *)ptr;
}

#define GFP_KERNEL 0U
#define GFP_ATOMIC 0U
#define __GFP_ZERO 1U

#define DUMP_PREFIX_NONE 0
#define DUMP_PREFIX_ADDRESS 1
#define DUMP_PREFIX_OFFSET 2
void print_hex_dump(const char *level, const char *prefix_str, int prefix_type, int rowsize, int groupsize, const void *buf, size_t len, bool ascii);
#define print_hex_dump_bytes(prefix_str, prefix_type, buf, len) do { (void)(buf); (void)(len); } while (0)
#define KERN_ERR ""
#define KERN_WARNING ""
#define KERN_INFO ""
#define KERN_DEBUG ""
#define KERN_EMERG ""
#define KERN_ALERT ""
#define KERN_CRIT ""
#define KERN_NOTICE ""
#define KERN_CONT ""

struct va_format { const char *fmt; va_list *va; };
int _printk(const char *fmt, ...) __printf(1, 2);
int vsnprintf(char *buf, size_t size, const char *fmt, va_list args);
int vscnprintf(char *buf, size_t size, const char *fmt, va_list args);
int vsscanf(const char *buf, const char *fmt, va_list args);
int sscanf(const char *buf, const char *fmt, ...) __attribute__((format(scanf, 2, 3)));
int snprintf(char *buf, size_t size, const char *fmt, ...) __printf(3, 4);
int scnprintf(char *buf, size_t size, const char *fmt, ...) __printf(3, 4);
int sprintf(char *buf, const char *fmt, ...) __printf(2, 3);
char *kvasprintf(gfp_t gfp, const char *fmt, va_list args);
char *kasprintf(gfp_t gfp, const char *fmt, ...) __printf(2, 3);
int hex_dump_to_buffer(const void *buf, size_t len, int rowsize, int groupsize, char *linebuf, size_t linebuflen, bool ascii);
void dump_stack(void);

#define printk(fmt, ...) _printk(fmt, ##__VA_ARGS__)
#define pr_err(fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define pr_warn(fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define pr_notice(fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define pr_info(fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define no_printk(fmt, ...) do { if (0) _printk(fmt, ##__VA_ARGS__); } while (0)
#define pr_debug(fmt, ...) no_printk(fmt, ##__VA_ARGS__)
#define pr_debug_ratelimited(fmt, ...) no_printk(fmt, ##__VA_ARGS__)
#define pr_info_ratelimited(fmt, ...) pr_info(fmt, ##__VA_ARGS__)
#define pr_info_once(fmt, ...) printk_once("lkpi: " fmt, ##__VA_ARGS__)
/* A continuation: no prefix, the line it extends already has one. */
#define pr_cont(fmt, ...) _printk(fmt, ##__VA_ARGS__)
#define pr_warn_ratelimited(fmt, ...) pr_warn(fmt, ##__VA_ARGS__)
#define printk_ratelimit() 1
#define printk_once(fmt, ...) ({ static bool _lkpi_once; int _r = 0; if (!_lkpi_once) { _lkpi_once = true; _r = _printk(fmt, ##__VA_ARGS__); } _r; })
#define pr_warn_once(fmt, ...) printk_once("lkpi: " fmt, ##__VA_ARGS__)
/* The console is written directly, there is no lock to defer around. */
#define printk_deferred(fmt, ...) _printk(fmt, ##__VA_ARGS__)

extern int oops_in_progress;
void lkpi_warn_at(const char *file, int line, const char *func);

#define WARN_ON(cond) ({ \
	int _warned = !!(cond); \
	if (_warned) \
		lkpi_warn_at(__FILE__, __LINE__, __func__); \
	_warned; })
#define WARN_ON_ONCE(cond) ({ \
	static bool _seen; \
	int _warned = !!(cond); \
	if (_warned && !_seen) { \
		_seen = true; \
		lkpi_warn_at(__FILE__, __LINE__, __func__); \
	} \
	_warned; })
#define WARN(cond, fmt, ...) ({ \
	int _warned = !!(cond); \
	if (_warned) { \
		lkpi_warn_at(__FILE__, __LINE__, __func__); \
		_printk("lkpi: WARNING " fmt, ##__VA_ARGS__); \
	} \
	_warned; })
#define WARN_RATELIMIT(cond, fmt, ...) WARN(cond, fmt, ##__VA_ARGS__)
#define WARN_ONCE(cond, fmt, ...) ({ \
	static bool _seen; \
	int _warned = !!(cond); \
	if (_warned && !_seen) { \
		_seen = true; \
		lkpi_warn_at(__FILE__, __LINE__, __func__); \
		_printk("lkpi: WARNING " fmt, ##__VA_ARGS__); \
	} \
	_warned; })
#define BUG() lkpi_halt(__FILE__, __LINE__)
#define BUG_ON(cond) do { if (cond) lkpi_halt(__FILE__, __LINE__); } while (0)

void lkpi_halt(const char *file, int line) __attribute__((noreturn));

void *memset(void *dst, int value, size_t count);
void *memcpy(void *dst, const void *src, size_t count);
void *memmove(void *dst, const void *src, size_t count);
int memcmp(const void *a, const void *b, size_t count);
size_t strlen(const char *text);
int strcmp(const char *a, const char *b);
int strncmp(const char *a, const char *b, size_t count);

#define u64_to_user_ptr(x) ((void __user *)(uintptr_t)(x))

void *kmalloc(size_t size, gfp_t flags);
void *kzalloc(size_t size, gfp_t flags);
void *kcalloc(size_t count, size_t size, gfp_t flags);
void *krealloc(void *ptr, size_t size, gfp_t flags);
void kfree(const void *ptr);
size_t ksize(const void *ptr);

#include <linux/stringify.h>
#include <linux/random.h>
#include <linux/math64.h>
#include <linux/kstrtox.h>
#include <linux/bitops.h>
#include <asm/byteorder.h>
#include <linux/atomic.h> /* READ_ONCE/WRITE_ONCE: real Linux has them in compiler.h, units such as lib/llist.c rely on that */
#if __has_include(<linux/hex.h>)
#include <linux/hex.h> /* hex_asc tables; only the DRM ladders stage the real header, lib/hexdump.c defines the table */
#endif

#include <linux/jump_label.h>
#define might_fault() do { } while (0)
#include <linux/timekeeping.h>
/* Real kernel.h users get memcpy/str* through other headers; string.h needs kernel.h first, so it comes last. */
#include <linux/string.h>
/* panic.h: taint bit numbers of the Linux ABI. */
enum lockdep_ok { LOCKDEP_STILL_OK, LOCKDEP_NOW_UNRELIABLE };
#define TAINT_PROPRIETARY_MODULE 0
#define TAINT_FORCED_MODULE 1
#define TAINT_CPU_OUT_OF_SPEC 2
#define TAINT_FORCED_RMMOD 3
#define TAINT_MACHINE_CHECK 4
#define TAINT_BAD_PAGE 5
#define TAINT_USER 6
#define TAINT_DIE 7
#define TAINT_OVERRIDDEN_ACPI_TABLE 8
#define TAINT_WARN 9
#define TAINT_CRAP 10
#define TAINT_FIRMWARE_WORKAROUND 11
#define TAINT_OOT_MODULE 12
#define TAINT_UNSIGNED_MODULE 13
#define TAINT_SOFTLOCKUP 14
#define TAINT_LIVEPATCH 15
#define TAINT_AUX 16
#define TAINT_RANDSTRUCT 17
#define TAINT_TEST 18
static inline void add_taint(unsigned int flag, enum lockdep_ok lockdep_ok) { (void)flag; (void)lockdep_ok; }
static inline void emergency_restart(void) { lkpi_halt(__FILE__, __LINE__); }
#define __is_constexpr(x) (sizeof(int) == sizeof(*(8 ? ((void *)((long)(x) * 0l)) : (int *)8)))
#ifndef __same_type
#define __same_type(a, b) __builtin_types_compatible_p(__typeof__(a), __typeof__(b))
#endif
#ifndef TAINT_USER
#define TAINT_USER 6
#endif
#define PTR_IF(cond, ptr) ((cond) ? (ptr) : NULL)
enum system_states {
	SYSTEM_BOOTING,
	SYSTEM_SCHEDULING,
	SYSTEM_FREEING_INITMEM,
	SYSTEM_RUNNING,
	SYSTEM_HALT,
	SYSTEM_POWER_OFF,
	SYSTEM_RESTART,
	SYSTEM_SUSPEND,
};
extern enum system_states system_state;
#endif
