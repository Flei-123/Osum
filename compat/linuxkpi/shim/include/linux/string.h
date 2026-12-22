/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_STRING_H
#define LKPI_LINUX_STRING_H
#include <linux/kernel.h>
#include <linux/string_choices.h>
ssize_t strscpy(char *dst, const char *src, size_t size);
ssize_t strscpy_pad(char *dst, const char *src, size_t size);
size_t strnlen(const char *text, size_t max);
size_t strlcpy(char *dst, const char *src, size_t size);
char *strchr(const char *s, int c);
char *strrchr(const char *s, int c);
char *strnchr(const char *s, size_t count, int c);
char *strcpy(char *dst, const char *src);
size_t strlcat(char *dst, const char *src, size_t size);
char *strsep(char **stringp, const char *delim);
char *strim(char *s);
static inline char *skip_spaces(const char *str) { while (*str == ' ' || (*str >= '\t' && *str <= '\r')) str++; return (char *)str; }
/* Length of the prefix when str starts with it, else 0 (so a match is also a usable offset). */
static inline size_t str_has_prefix(const char *str, const char *prefix) { size_t len = strlen(prefix); return strncmp(str, prefix, len) ? 0 : len; }
int match_string(const char *const *array, size_t n, const char *string);
#define sysfs_match_string(array, str) match_string((array), ARRAY_SIZE(array), (str))
void *memset32(u32 *dst, u32 value, size_t count);
void *memset64(u64 *dst, u64 value, size_t count);
char *strstr(const char *haystack, const char *needle);
void *memchr_inv(const void *start, int c, size_t bytes);
static inline bool mem_is_zero(const void *s, size_t n) { return !memchr_inv(s, 0, n); }
static inline void memset_p(void **p, void *v, size_t n) { memset64((u64 *)p, (uintptr_t)v, n); }
/* Copy a string into a fixed byte array without a terminator and pad the rest (kernel string.h strtomem_pad). */
#define strtomem_pad(dest, src, pad) do { \
	size_t __dest_len = sizeof(dest); \
	size_t __len = strnlen(src, __dest_len); \
	memcpy(dest, src, __len); \
	memset((char *)(dest) + __len, pad, __dest_len - __len); } while (0)
void *memchr(const void *s, int c, size_t n);
#define memset_after(obj, v, member) memset((u8 *)(obj) + __builtin_offsetof(__typeof__(*(obj)), member) + sizeof((obj)->member), (v), sizeof(*(obj)) - __builtin_offsetof(__typeof__(*(obj)), member) - sizeof((obj)->member))
#define memset_startat(obj, v, member) memset((u8 *)(obj) + __builtin_offsetof(__typeof__(*(obj)), member), (v), sizeof(*(obj)) - __builtin_offsetof(__typeof__(*(obj)), member))
char *strchrnul(const char *s, int c);
#endif
