#include "app_shortcut.h"

#include <windows.h>

#include <propkey.h>
#include <propsys.h>
#include <propvarutil.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <string>

#include <wrl/client.h>

// restore_notifier.dart의 _aumid와 동일해야 한다.
static const wchar_t* kToastAumid = L"dev.displayalign.DisplayAlign";

bool EnsureToastShortcut() {
  PWSTR programs_raw = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_Programs, KF_FLAG_DEFAULT,
                                  nullptr, &programs_raw))) {
    return false;
  }
  std::wstring shortcut_path(programs_raw);
  CoTaskMemFree(programs_raw);
  shortcut_path += L"\\Display Align.lnk";

  wchar_t exe_path[MAX_PATH];
  if (GetModuleFileNameW(nullptr, exe_path, MAX_PATH) == 0) {
    return false;
  }

  Microsoft::WRL::ComPtr<IShellLinkW> link;
  HRESULT hr = CoCreateInstance(CLSID_ShellLink, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&link));
  if (FAILED(hr)) return false;
  link->SetPath(exe_path);
  link->SetDescription(L"Display Align");
  link->SetIconLocation(exe_path, 0);

  Microsoft::WRL::ComPtr<IPropertyStore> store;
  hr = link.As(&store);
  if (FAILED(hr)) return false;
  PROPVARIANT value;
  InitPropVariantFromString(kToastAumid, &value);
  hr = store->SetValue(PKEY_AppUserModel_ID, value);
  PropVariantClear(&value);
  if (FAILED(hr)) return false;

  Microsoft::WRL::ComPtr<IPersistFile> file;
  hr = link.As(&file);
  if (FAILED(hr)) return false;
  // 매 실행 갱신(덮어쓰기) — 경로가 바뀌어도 최신을 유지.
  return SUCCEEDED(file->Save(shortcut_path.c_str(), TRUE));
}
