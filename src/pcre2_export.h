/* Library-side declarations and definitions. Include after config.h and
before pcre2.h, which otherwise declares DLL imports on Windows. Preserve
overrides, including pcre2test's application view of the declarations. */

#if defined __cplusplus
#error This project uses C99. C++ is not supported.
#endif

#ifndef PCRE2_EXP_DECL
#if defined(PCRE2_STATIC)
#define PCRE2_EXP_DECL extern
#elif defined(_WIN32)
#define PCRE2_EXP_DECL extern __declspec(dllexport)
#else
#define PCRE2_EXP_DECL extern PCRE2_EXPORT
#endif
#endif

#ifndef PCRE2_EXP_DEFN
#if defined(PCRE2_STATIC)
#define PCRE2_EXP_DEFN extern
#elif defined(_WIN32)
#define PCRE2_EXP_DEFN extern __declspec(dllexport)
#else
#define PCRE2_EXP_DEFN extern PCRE2_EXPORT
#endif
#endif
