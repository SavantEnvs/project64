// Fuzz project64's INI parser (Source/Common/IniFile.cpp, CIniFileT<CFile>), the reader behind
// Project64.rdb, Project64.cfg and every plugin's settings file. The input is written to a fresh
// temp file (CIniFile only reads by path), parsed read-only and queried the way the emulator
// reads its settings, then reopened read-write and edited, which exercises the section index
// rebuild and in-place rewrite. Nothing is kept between inputs: each run uses its own file.
#include <Common/IniFile.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <unistd.h>

static std::string WriteTemp(const uint8_t * data, size_t size)
{
    const char * dir = getenv("TMPDIR");
    std::string path = std::string(dir && *dir ? dir : "/tmp") + "/p64ini-XXXXXX";
    int fd = mkstemp(&path[0]);
    if (fd < 0)
    {
        return std::string();
    }
    size_t off = 0;
    while (off < size)
    {
        ssize_t n = write(fd, data + off, size - off);
        if (n <= 0)
        {
            break;
        }
        off += (size_t)n;
    }
    close(fd);
    return path;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    std::string path = WriteTemp(data, size);
    if (path.empty())
    {
        return 0;
    }
    std::string firstSection, lastSection;
    {
        CIniFile ini(path.c_str(), false, true);
        CIniFile::SectionList sections;
        ini.GetVectorOfSections(sections);
        for (const std::string & section : sections)
        {
            if (firstSection.empty())
            {
                firstSection = section;
            }
            lastSection = section;
            CIniFile::strlist keys;
            ini.GetKeyList(section.c_str(), keys);
            for (const std::string & key : keys)
            {
                std::string value;
                ini.GetString(section.c_str(), key.c_str(), "", value);
                char buf[64];
                ini.GetString(section.c_str(), key.c_str(), "", buf, sizeof(buf));
                ini.GetNumber(section.c_str(), key.c_str(), 0);
                ini.EntryExists(section.c_str(), key.c_str());
            }
            CIniFile::KeyValueData kv;
            ini.GetKeyValueData(section.c_str(), kv);
        }
        ini.GetString("Settings", "Version", "");
    }
    {
        CIniFile ini(path.c_str(), false, false);
        ini.SetAutoFlush(false);
        ini.SaveString(firstSection.c_str(), "FuzzKey", "FuzzValue");
        ini.SaveNumber("FuzzSection", "Number", 1234);
        if (!lastSection.empty() && lastSection != firstSection)
        {
            ini.DeleteSection(lastSection.c_str());
        }
        ini.FlushChanges();
        CIniFile::SectionList sections;
        ini.GetVectorOfSections(sections);
    }
    unlink(path.c_str());
    return 0;
}
