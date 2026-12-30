// SPDX-License-Identifier: GPL-2.0-only
// A made-up ACPI OpRegion with a minimal VBT: an internal eDP on port A and a DisplayPort on the first Type-C port.
#include "fake_opregion.h"

#define ASLS_PHYS 0x7f000000ULL
#define OPREGION_SIZE 0x2000
#define VBT_AT 0x400
#define RVDA_REL 0x2000ULL
#define VBT_ROOM 0x200

#define MBOXES_ACPI_ASLE 0x05
#define OFF_MINOR 0x16
#define OFF_MAJOR 0x17
#define OFF_MBOXES 0x58
#define OFF_RVDA 0x3ba
#define OFF_RVDS 0x3c2

#define VBT_HEADER_SIZE 48
#define BDB_HEADER_SIZE 22
#define BDB_VERSION 237
#define BDB_GENERAL_DEFINITIONS 2
#define DEFS_HEADER_SIZE 5
#define CHILD_SIZE 39
#define CHILDREN 2
#define DEVICE_TYPE_EDP 0x78c6
#define DEVICE_TYPE_DP 0x68c6
#define DVO_PORT_DPA 10
#define DVO_PORT_DPD 9 /* PORT_TC1 shares the enum value of PORT_D on Tiger Lake */

static unsigned char opregion[OPREGION_SIZE];
static unsigned char external[VBT_ROOM];
static int present;
static int has_external;

static void put(unsigned char *at, unsigned long long value, unsigned int bytes)
{
	unsigned int i;

	for (i = 0; i < bytes; i++)
		at[i] = (unsigned char)(value >> (8 * i));
}

static void text(unsigned char *at, const char *s)
{
	while (*s)
		*at++ = (unsigned char)*s++;
}

static void child(unsigned char *at, unsigned int type, unsigned char port)
{
	put(at, 1, 2);
	put(at + 2, type, 2);
	at[16] = port;
}

static unsigned int build_vbt(unsigned char *vbt)
{
	unsigned int block = DEFS_HEADER_SIZE + CHILDREN * CHILD_SIZE;
	unsigned int bdb_size = BDB_HEADER_SIZE + 3 + block;
	unsigned char *bdb = vbt + VBT_HEADER_SIZE;
	unsigned char *defs = bdb + BDB_HEADER_SIZE + 3;

	text(vbt, "$VBT FAKE TIGERLAKE");
	put(vbt + 20, 100, 2);
	put(vbt + 22, VBT_HEADER_SIZE, 2);
	put(vbt + 24, VBT_HEADER_SIZE + bdb_size, 2);
	put(vbt + 28, VBT_HEADER_SIZE, 4);
	text(bdb, "BIOS_DATA_BLOCK ");
	put(bdb + 16, BDB_VERSION, 2);
	put(bdb + 18, BDB_HEADER_SIZE, 2);
	put(bdb + 20, bdb_size, 2);
	bdb[BDB_HEADER_SIZE] = BDB_GENERAL_DEFINITIONS;
	put(bdb + BDB_HEADER_SIZE + 1, block, 2);
	defs[4] = CHILD_SIZE;
	child(defs + DEFS_HEADER_SIZE, DEVICE_TYPE_EDP, DVO_PORT_DPA);
	child(defs + DEFS_HEADER_SIZE + CHILD_SIZE, DEVICE_TYPE_DP, DVO_PORT_DPD);
	return VBT_HEADER_SIZE + bdb_size;
}

static int same(const char *a, const char *b)
{
	while (*a && *a == *b) {
		a++;
		b++;
	}
	return *a == *b;
}

int fake_opregion_select(const char *kind)
{
	int external_vbt = same(kind, "rvda");

	if (!external_vbt && !same(kind, "vbt") && !same(kind, "badvbt"))
		return 0;
	text(opregion, "IntelGraphicsMem");
	opregion[OFF_MINOR] = 1;
	opregion[OFF_MAJOR] = 2;
	put(opregion + OFF_MBOXES, MBOXES_ACPI_ASLE, 4);
	if (external_vbt) {
		put(opregion + OFF_RVDA, RVDA_REL, 8);
		put(opregion + OFF_RVDS, build_vbt(external), 4);
	} else {
		build_vbt(opregion + VBT_AT);
	}
	if (same(kind, "badvbt"))
		opregion[VBT_AT] = 'X';
	has_external = external_vbt;
	present = 1;
	return 1;
}

unsigned long long fake_opregion_asls(void)
{
	return present ? ASLS_PHYS : 0;
}

unsigned long long fake_opregion_copy(unsigned long long phys, unsigned long long size, void *dst)
{
	const unsigned char *from = 0;
	unsigned long long limit = 0, i;

	if (present && phys == ASLS_PHYS) {
		from = opregion;
		limit = OPREGION_SIZE;
	} else if (present && has_external && phys == ASLS_PHYS + RVDA_REL) {
		from = external;
		limit = VBT_ROOM;
	}
	if (!from || size > limit)
		return 0;
	for (i = 0; i < size; i++)
		((unsigned char *)dst)[i] = from[i];
	return 1;
}
