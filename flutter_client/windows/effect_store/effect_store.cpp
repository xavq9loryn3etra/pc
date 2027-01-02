// Popcorn's own d3dcompiler_47.dll: Windows' effect compiler, remembering
// its answers between launches.
//
// On Windows, Flutter (through ANGLE) has each drawing effect made by
// D3DCompile the first time it's drawn, some 10 ms each on the thread that
// draws, and Flutter keeps none of them: the same hundred or so were made
// again at every launch, as the home was first scrolled and the first title
// opened (owner's PC, 2 Jan 2027: 96 effects, 1.1 s). ANGLE takes whichever
// d3dcompiler_47.dll is already loaded, so main.cpp loads this one first.
// It hands each request to Windows' own compiler (System32) and keeps the
// result in %LOCALAPPDATA%\com.popcorn\effects.bin
// (which the uninstaller removes); the same request next time
// is answered from there. The player's ANGLE goes through it too.
//
// The app also comes with the effects its own screens need (effects.bin
// beside this DLL), so a first launch has them too.
//
// Whatever goes wrong with either file, the compiler is asked, as before.

#include <windows.h>

#include <bcrypt.h>
#include <d3dcompiler.h>
#include <shlobj.h>

#include <array>
#include <cstdint>
#include <cstring>
#include <map>
#include <string>
#include <vector>

namespace {

using Hash = std::array<uint8_t, 32>;

// What a stored effect starts with in the file.
struct Header {
  uint32_t magic;
  uint32_t size;
  Hash key;
  Hash check;  // of the effect itself
};

constexpr uint32_t kMagic = 0x31504650;  // "PFP1"
constexpr uint32_t kMaxEffect = 1 << 20;
// Far more than the app draws with; past it the file starts over.
constexpr uint64_t kMaxFile = 16ull << 20;

SRWLOCK g_lock = SRWLOCK_INIT;
bool g_opened = false;
HANDLE g_file = INVALID_HANDLE_VALUE;
uint64_t g_file_size = 0;
std::map<Hash, std::vector<uint8_t>> g_effects;

struct Compiler {
  HMODULE module = nullptr;
  pD3DCompile compile = nullptr;
  pD3DDisassemble disassemble = nullptr;
  HRESULT(WINAPI* create_blob)(SIZE_T, ID3DBlob**) = nullptr;
};

// Windows' own compiler, by its full path: by name it would be this one.
const Compiler& System() {
  static const Compiler compiler = [] {
    Compiler c;
    wchar_t path[MAX_PATH];
    const UINT length = ::GetSystemDirectoryW(path, MAX_PATH);
    if (length == 0 || length > MAX_PATH - 32) return c;
    ::wcscat_s(path, L"\\d3dcompiler_47.dll");
    c.module = ::LoadLibraryExW(path, nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!c.module) return c;
    c.compile = reinterpret_cast<pD3DCompile>(
        ::GetProcAddress(c.module, "D3DCompile"));
    c.disassemble = reinterpret_cast<pD3DDisassemble>(
        ::GetProcAddress(c.module, "D3DDisassemble"));
    c.create_blob = reinterpret_cast<HRESULT(WINAPI*)(SIZE_T, ID3DBlob**)>(
        ::GetProcAddress(c.module, "D3DCreateBlob"));
    return c;
  }();
  return compiler;
}

bool HashOf(const void* data, size_t size, Hash* out) {
  return size <= ULONG_MAX &&
         ::BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0,
                      static_cast<PUCHAR>(const_cast<void*>(data)),
                      static_cast<ULONG>(size), out->data(),
                      static_cast<ULONG>(out->size())) >= 0;
}

// Everything the compiler's answer depends on, each part with its length so
// that two different requests never read the same.
bool KeyOf(const void* source, size_t source_size, const char* name,
           const D3D_SHADER_MACRO* defines, const char* entry,
           const char* target, UINT flags1, UINT flags2, Hash* key) {
  std::string all;
  all.reserve(source_size + 256);
  const auto add = [&all](const void* data, size_t size) {
    const uint64_t length = size;
    all.append(reinterpret_cast<const char*>(&length), sizeof(length));
    if (size) all.append(static_cast<const char*>(data), size);
  };
  const auto text = [&add](const char* value) {
    add(value ? value : "", value ? std::strlen(value) + 1 : 0);
  };
  add(&flags1, sizeof(flags1));
  add(&flags2, sizeof(flags2));
  text(name);
  text(entry);
  text(target);
  for (; defines && defines->Name; ++defines) {
    text(defines->Name);
    text(defines->Definition);
  }
  add(source, source_size);
  return HashOf(all.data(), all.size(), key);
}

void StartOver() {
  ::SetFilePointerEx(g_file, LARGE_INTEGER{}, nullptr, FILE_BEGIN);
  ::SetEndOfFile(g_file);
  g_file_size = 0;
}

// Reads the effects in [file]. Gives how far they're whole: after that it's
// one cut short (the app was ended while writing it), or nothing.
uint64_t Read(HANDLE file) {
  LARGE_INTEGER size;
  if (!::GetFileSizeEx(file, &size) || size.QuadPart == 0 ||
      static_cast<uint64_t>(size.QuadPart) > kMaxFile) {
    return 0;
  }
  std::vector<uint8_t> all(static_cast<size_t>(size.QuadPart));
  DWORD read = 0;
  if (!::ReadFile(file, all.data(), static_cast<DWORD>(all.size()), &read,
                  nullptr) ||
      read != all.size()) {
    return 0;
  }
  size_t at = 0;
  while (all.size() - at >= sizeof(Header)) {
    Header header;
    std::memcpy(&header, all.data() + at, sizeof(header));
    const size_t left = all.size() - at - sizeof(header);
    if (header.magic != kMagic || header.size == 0 ||
        header.size > kMaxEffect || header.size > left) {
      break;
    }
    const uint8_t* effect = all.data() + at + sizeof(header);
    Hash check;
    if (!HashOf(effect, header.size, &check) || check != header.check) break;
    g_effects[header.key].assign(effect, effect + header.size);
    at += sizeof(header) + header.size;
  }
  return at;
}

// The effects that come with the app, beside this DLL: what its screens draw
// with, so the first launch is smooth as well. An effect is the same on
// every computer; one that asks for others just has them made.
void ReadOwn() {
  HMODULE self = nullptr;
  wchar_t path[MAX_PATH];
  if (!::GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                                GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&ReadOwn), &self)) {
    return;
  }
  const DWORD length = ::GetModuleFileNameW(self, path, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return;
  wchar_t* name = ::wcsrchr(path, L'\\');
  if (!name) return;
  const std::wstring own = std::wstring(path, name + 1) + L"effects.bin";
  const HANDLE file =
      ::CreateFileW(own.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
                    OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  Read(file);
  ::CloseHandle(file);
}

void Open() {
  g_opened = true;
  ReadOwn();
  PWSTR base = nullptr;
  if (FAILED(::SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr,
                                    &base))) {
    ::CoTaskMemFree(base);
    return;
  }
  std::wstring path = std::wstring(base) + L"\\com.popcorn";
  ::CoTaskMemFree(base);
  ::CreateDirectoryW(path.c_str(), nullptr);
  path += L"\\effects.bin";
  g_file = ::CreateFileW(path.c_str(), GENERIC_READ | GENERIC_WRITE,
                         FILE_SHARE_READ, nullptr, OPEN_ALWAYS,
                         FILE_ATTRIBUTE_NORMAL, nullptr);
  if (g_file == INVALID_HANDLE_VALUE) return;
  g_file_size = Read(g_file);
  LARGE_INTEGER end;
  end.QuadPart = static_cast<LONGLONG>(g_file_size);
  ::SetFilePointerEx(g_file, end, nullptr, FILE_BEGIN);
  ::SetEndOfFile(g_file);
}

void Keep(const Hash& key, const void* effect, size_t size) {
  if (size == 0 || size > kMaxEffect) return;
  const auto* bytes = static_cast<const uint8_t*>(effect);
  if (!g_effects.emplace(key, std::vector<uint8_t>(bytes, bytes + size))
           .second ||
      g_file == INVALID_HANDLE_VALUE) {
    return;
  }
  Header header{kMagic, static_cast<uint32_t>(size), key, {}};
  if (!HashOf(effect, size, &header.check)) return;
  if (g_file_size + sizeof(header) + size > kMaxFile) StartOver();
  std::vector<uint8_t> record(sizeof(header) + size);
  std::memcpy(record.data(), &header, sizeof(header));
  std::memcpy(record.data() + sizeof(header), effect, size);
  DWORD written = 0;
  if (::WriteFile(g_file, record.data(), static_cast<DWORD>(record.size()),
                  &written, nullptr) &&
      written == record.size()) {
    g_file_size += written;
    return;
  }
  // A full disk, say: what was there stays readable, and no more is kept
  // this time.
  LARGE_INTEGER end;
  end.QuadPart = static_cast<LONGLONG>(g_file_size);
  ::SetFilePointerEx(g_file, end, nullptr, FILE_BEGIN);
  ::SetEndOfFile(g_file);
  ::CloseHandle(g_file);
  g_file = INVALID_HANDLE_VALUE;
}

// The kept effect for [key], as the compiler gives it.
bool Kept(const Hash& key, ID3DBlob** code) {
  ::AcquireSRWLockExclusive(&g_lock);
  if (!g_opened) Open();
  const auto found = g_effects.find(key);
  const bool kept =
      found != g_effects.end() &&
      SUCCEEDED(System().create_blob(found->second.size(), code));
  if (kept) {
    std::memcpy((*code)->GetBufferPointer(), found->second.data(),
                found->second.size());
  }
  ::ReleaseSRWLockExclusive(&g_lock);
  return kept;
}

}  // namespace

extern "C" HRESULT WINAPI PopcornD3DCompile(
    LPCVOID source, SIZE_T source_size, LPCSTR name,
    const D3D_SHADER_MACRO* defines, ID3DInclude* include, LPCSTR entry,
    LPCSTR target, UINT flags1, UINT flags2, ID3DBlob** code,
    ID3DBlob** errors) {
  const Compiler& system = System();
  if (!system.compile) return E_NOTIMPL;
  Hash key;
  const bool keepable =
      source && code && !include && system.create_blob &&
      KeyOf(source, source_size, name, defines, entry, target, flags1, flags2,
            &key);
  if (keepable && Kept(key, code)) {
    if (errors) *errors = nullptr;
    return S_OK;
  }
  const HRESULT result =
      system.compile(source, source_size, name, defines, include, entry,
                     target, flags1, flags2, code, errors);
  if (keepable && result == S_OK && *code) {
    ::AcquireSRWLockExclusive(&g_lock);
    Keep(key, (*code)->GetBufferPointer(), (*code)->GetBufferSize());
    ::ReleaseSRWLockExclusive(&g_lock);
  }
  return result;
}

extern "C" HRESULT WINAPI PopcornD3DDisassemble(LPCVOID data, SIZE_T size,
                                                UINT flags, LPCSTR comments,
                                                ID3DBlob** text) {
  const Compiler& system = System();
  return system.disassemble
             ? system.disassemble(data, size, flags, comments, text)
             : E_NOTIMPL;
}
