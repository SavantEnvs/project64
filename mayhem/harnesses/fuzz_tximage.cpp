// Fuzz project64's hi-res texture-pack image readers (Source/Project64-video/TextureEnhancer/
// TxImage.cpp): TxImage::readPNG (vendored libpng 1.4.7 + zlib), readBMP and readDDS. These are
// what TxHiResCache calls on every file of a user-installed texture pack, choosing the reader by
// file extension (.png / .bmp / .dds). Here the first input byte stands in for the extension and
// the rest is the file, opened in memory with fmemopen (the readers only fread/fseek the FILE*).
// Nothing is kept between inputs: TxImage has no state and each input gets its own FILE.
#include <Project64-video/TextureEnhancer/TxImage.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 2)
    {
        return -1;
    }
    const uint8_t kind = data[0] % 3;
    FILE * fp = fmemopen((void *)(data + 1), size - 1, "rb");
    if (fp == nullptr)
    {
        return 0;
    }
    TxImage reader;
    int width = 0, height = 0;
    uint16 format = 0;
    uint8 * image = nullptr;
    switch (kind)
    {
    case 0: image = reader.readPNG(fp, &width, &height, &format); break;
    case 1: image = reader.readBMP(fp, &width, &height, &format); break;
    default: image = reader.readDDS(fp, &width, &height, &format); break;
    }
    fclose(fp);
    free(image);
    return 0;
}
