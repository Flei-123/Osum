/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MEM_ENCRYPT_H
#define LKPI_LINUX_MEM_ENCRYPT_H
/* CONFIG_ARCH_HAS_MEM_ENCRYPT=n: no SME/SEV mapping bits. */
#define pgprot_encrypted(prot) (prot)
#define pgprot_decrypted(prot) (prot)
#endif
