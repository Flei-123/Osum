/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_CTYPE_H
#define LKPI_LINUX_CTYPE_H
/* ASCII only, like the kernel's table: bytes above 0x7f are never classified. */
static inline int isdigit(int c) { return c >= '0' && c <= '9'; }
static inline int islower(int c) { return c >= 'a' && c <= 'z'; }
static inline int isupper(int c) { return c >= 'A' && c <= 'Z'; }
static inline int isalpha(int c) { return islower(c) || isupper(c); }
static inline int isalnum(int c) { return isalpha(c) || isdigit(c); }
static inline int isascii(int c) { return (unsigned int)c <= 0x7f; }
static inline int isprint(int c) { return c >= 0x20 && c < 0x7f; }
static inline int isxdigit(int c) { return isdigit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'); }
static inline int isspace(int c) { return c == ' ' || (c >= '\t' && c <= '\r'); }
static inline int tolower(int c) { return isupper(c) ? c + ('a' - 'A') : c; }
#define __tolower(c) tolower(c)
static inline int toupper(int c) { return islower(c) ? c - ('a' - 'A') : c; }
#endif
