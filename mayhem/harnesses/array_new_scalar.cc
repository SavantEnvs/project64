// Replaceable allocation functions (C++ [new.delete.array]): route array new/delete through the
// scalar forms. Upstream's CIniFileBase holds `new char[]` buffers in std::unique_ptr<char>
// (Source/Common/IniFile.cpp:104/137/185/211/...), so every file it reads is released with scalar
// `delete` — an ASan alloc-dealloc-mismatch (CWE-762) on every input, which would make the target
// abort on every input and never reach the parser. With array allocations recorded as scalar,
// ASan still checks every overflow, use-after-free and double free in those buffers; only the
// new[]-vs-delete pairing is not reported. The mismatch itself is a known upstream defect, noted in the PR.
#include <cstddef>
#include <new>

void * operator new[](std::size_t size) { return ::operator new(size); }
void * operator new[](std::size_t size, const std::nothrow_t & tag) noexcept { return ::operator new(size, tag); }
void operator delete[](void * p) noexcept { ::operator delete(p); }
void operator delete[](void * p, std::size_t) noexcept { ::operator delete(p); }
void operator delete[](void * p, const std::nothrow_t &) noexcept { ::operator delete(p); }
