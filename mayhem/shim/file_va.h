// Compile shim for Source/Common/File.cpp only: its non-Windows CFile::ReadInterger calls
// va_start(args, Format) on an undeclared name in a non-variadic function, which does not
// compile on Linux. Make va_start a no-op so the file builds unchanged; ReadInterger is not
// reached by the INI / enhancement parsers we fuzz.
#include <cstdarg>
#undef va_start
#define va_start(ap, last) ((void)0)
