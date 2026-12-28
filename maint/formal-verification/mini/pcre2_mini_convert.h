#ifndef PCRE2_MINI_CONVERT_H
#define PCRE2_MINI_CONVERT_H

#include <pcre2.h>

/* Standalone teaching specimen, not part of the PCRE2 ABI. */
enum { MINI_OK, MINI_ESCAPE, MINI_OVERFLOW, MINI_SHORT };

int pcre2_mini_convert(PCRE2_SPTR, PCRE2_SIZE, PCRE2_UCHAR *, PCRE2_SIZE,
                       PCRE2_SIZE *, PCRE2_SIZE *);

#endif
