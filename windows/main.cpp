#define UNICODE
#define _UNICODE
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <commdlg.h>
#include <filesystem>
#include <string>
#include <optional>
#include "resource.h"

namespace fs = std::filesystem;
constexpr wchar_t store[] = L"Software\\Keycap Launcher";
constexpr wchar_t spotify[] = L"SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify";
constexpr UINT trayMessage = WM_APP + 1;
struct Assignment { UINT key; std::wstring target; };

class Launcher {
public:
    HWND window{};
    bool recording{};
    ULONGLONG hintDue{};
    static constexpr UINT_PTR hintTimer = 1;
    std::optional<UINT> pending;
    int registration{};
    std::optional<Assignment> saved;
    std::wstring target = L"Spotify";
    NOTIFYICONDATAW icon{sizeof(icon)};

    void status(const std::wstring& text) { SetDlgItemTextW(window, IDC_STATUS, text.c_str()); }
    void show() { ShowWindow(window, SW_RESTORE); SetForegroundWindow(window); }
    void updateTitle() {
        auto name = target == L"Spotify" ? target : fs::path(target).stem().wstring();
        SetDlgItemTextW(window, IDC_TARGET, (L"Open " + name + L" with a key").c_str());
    }
    void describe() {
        status(L"F" + std::to_wstring(saved->key - VK_F1 + 1) +
               L" opens this app across keyboards. Remove the assignment to restore the key.");
    }
    void addIcon() {
        icon.hWnd = window; icon.uID = 1; icon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
        icon.uCallbackMessage = trayMessage; icon.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
        wcscpy_s(icon.szTip, L"Keycap Launcher - open setup");
        Shell_NotifyIconW(NIM_ADD, &icon);
    }
    void restore() {
        DWORD bytes = 0;
        auto read = RegGetValueW(HKEY_CURRENT_USER, store, L"Binding", RRF_RT_REG_SZ, nullptr, nullptr, &bytes);
        if (read == ERROR_FILE_NOT_FOUND) return;
        if (read != ERROR_SUCCESS || bytes < 4 || bytes > 131072) { status(L"Could not read the saved assignment."); return; }
        std::wstring payload(bytes / sizeof(wchar_t), L'\0');
        if (RegGetValueW(HKEY_CURRENT_USER, store, L"Binding", RRF_RT_REG_SZ, nullptr, payload.data(), &bytes) != ERROR_SUCCESS) {
            status(L"Could not read the saved assignment."); return;
        }
        payload.resize(wcslen(payload.c_str()));
        if (payload.size() < 2 || payload[0] < VK_F1 || payload[0] > VK_F11) { status(L"Choose an app to repair the saved assignment."); return; }
        target = payload.substr(1);
        saved = Assignment{static_cast<UINT>(payload[0]), target};
        updateTitle();
        if (RegisterHotKey(window, 1, MOD_NOREPEAT, saved->key)) { registration = 1; describe(); }
        else status(L"Your saved key is unavailable. Set up another key.");
    }
    bool installed(const std::wstring& item) const {
        if (item != L"Spotify") return GetFileAttributesW(item.c_str()) != INVALID_FILE_ATTRIBUTES;
        if (!classicSpotify().empty()) return true;
        auto apps = L"shell:AppsFolder\\" + std::wstring(spotify);
        PIDLIST_ABSOLUTE pidl{};
        HRESULT hr = SHParseDisplayName(apps.c_str(), nullptr, &pidl, 0, nullptr);
        CoTaskMemFree(pidl);
        return SUCCEEDED(hr);
    }
    std::wstring classicSpotify() const {
        PWSTR roaming{};
        if (FAILED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &roaming))) return {};
        auto path = fs::path(roaming) / L"Spotify" / L"Spotify.exe";
        CoTaskMemFree(roaming);
        return GetFileAttributesW(path.c_str()) == INVALID_FILE_ATTRIBUTES ? L"" : path.wstring();
    }
    void launch() {
        auto path = saved->target;
        if (path == L"Spotify") {
            path = classicSpotify();
            if (path.empty()) path = L"shell:AppsFolder\\" + std::wstring(spotify);
        }
        SHELLEXECUTEINFOW open{sizeof(open)};
        open.hwnd = window; open.fMask = SEE_MASK_FLAG_NO_UI; open.lpFile = path.c_str(); open.nShow = SW_SHOWNORMAL;
        if (!ShellExecuteExW(&open)) { show(); status(L"Could not open the assigned app. Choose an installed app and set up the key again."); }
    }
    void clearHint() {
        KillTimer(window, hintTimer);
        hintDue = 0;
    }
    void cancelSetup() {
        clearHint();
        pending.reset();
        if (recording) status(L"Setup canceled.");
        recording = false;
    }
    void showHint() {
        if (!hintDue || GetTickCount64() < hintDue) return;
        clearHint();
        if (recording && GetForegroundWindow() == window)
            status(L"Did brightness or volume change? Hold Fn and press the same key again. Esc cancels.");
    }
    void record() {
        clearHint();
        pending.reset();
        recording = installed(target);
        if (recording) {
            hintDue = GetTickCount64() + 6000;
            SetTimer(window, hintTimer, 6000, nullptr);
        }
        status(recording ? L"Put on your cap and press it. Esc cancels."
                         : L"Install the app or choose another installed app first.");
    }
    void assign(UINT key) {
        clearHint();
        bool reuse = registration && saved && saved->key == key;
        int next = reuse ? registration : (registration == 1 ? 2 : 1);
        if (!reuse && !RegisterHotKey(window, next, MOD_NOREPEAT, key)) { status(L"This key is unavailable. Try another position."); return; }
        auto payload = std::wstring(1, static_cast<wchar_t>(key)) + target;
        if (RegSetKeyValueW(HKEY_CURRENT_USER, store, L"Binding", REG_SZ, payload.c_str(),
                            static_cast<DWORD>((payload.size() + 1) * sizeof(wchar_t))) != ERROR_SUCCESS) {
            if (!reuse) UnregisterHotKey(window, next);
            status(L"Could not save the assignment. Try again."); return;
        }
        if (!reuse && registration) UnregisterHotKey(window, registration);
        saved = Assignment{key, target}; registration = next; recording = false;
        describe(); launch();
    }
    bool capture(const MSG& msg) {
        if (!recording || GetForegroundWindow() != window) return false;
        auto key = static_cast<UINT>(msg.wParam);
        if ((msg.message == WM_KEYUP || msg.message == WM_SYSKEYUP) && pending == key) { pending.reset(); assign(key); return true; }
        if (msg.message != WM_KEYDOWN && msg.message != WM_SYSKEYDOWN) return false;
        clearHint();
        if (key == VK_ESCAPE) { pending.reset(); recording = false; status(L"Setup canceled."); return true; }
        if (key == VK_F12) { status(L"Windows reserves F12. Try another position."); return true; }
        if (key < VK_F1 || key > VK_F11) { status(L"Press a function key (F1–F11). Esc cancels."); return false; }
        for (int modifier : {VK_SHIFT,VK_CONTROL,VK_MENU,VK_LWIN,VK_RWIN})
            if (GetKeyState(modifier) < 0) return false;
        if (!(msg.lParam & (1L << 30))) pending = key;
        return true;
    }
    void choose() {
        cancelSetup();
        wchar_t file[MAX_PATH]{};
        OPENFILENAMEW dialog{sizeof(dialog)};
        dialog.hwndOwner = window; dialog.lpstrFilter = L"Applications (*.exe)\0*.exe\0";
        dialog.lpstrFile = file; dialog.nMaxFile = MAX_PATH;
        dialog.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
        if (GetOpenFileNameW(&dialog)) { target = file; updateTitle(); record(); }
    }
    void remove() {
        cancelSetup();
        auto rc = RegDeleteKeyValueW(HKEY_CURRENT_USER, store, L"Binding");
        if (rc != ERROR_SUCCESS && rc != ERROR_FILE_NOT_FOUND) { status(L"Could not remove the saved assignment."); return; }
        if (registration) UnregisterHotKey(window, registration);
        registration = 0; saved.reset(); recording = false; pending.reset(); status(L"Assignment removed. The key is available again.");
    }
};

INT_PTR CALLBACK dialogProc(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
    auto app = reinterpret_cast<Launcher*>(GetWindowLongPtrW(hwnd, DWLP_USER));
    static UINT taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    if (msg == WM_INITDIALOG) {
        app = reinterpret_cast<Launcher*>(l); app->window = hwnd;
        SetWindowLongPtrW(hwnd, DWLP_USER, l); app->addIcon(); app->restore(); return TRUE;
    }
    if (!app) return FALSE;
    if (msg == taskbarCreated) { app->addIcon(); return TRUE; }
    switch (msg) {
    case WM_TIMER:
        if (w != Launcher::hintTimer) return FALSE;
        app->showHint(); return TRUE;
    case WM_HOTKEY:
        if (app->registration && static_cast<int>(w) == app->registration && app->saved) {
            if (app->recording && GetForegroundWindow() == hwnd) app->assign(app->saved->key);
            else app->launch();
        }
        return TRUE;
    case WM_ACTIVATE:
        if (LOWORD(w) == WA_INACTIVE) app->cancelSetup();
        return FALSE;
    case WM_COMMAND:
        switch (LOWORD(w)) {
        case IDC_PICK: app->choose(); break;
        case IDC_RECORD: app->record(); break;
        case IDC_REMOVE: app->remove(); break;
        case IDC_QUIT: DestroyWindow(hwnd); break;
        case IDCANCEL: SendMessageW(hwnd, WM_CLOSE, 0, 0); break;
        default: return FALSE;
        }
        return TRUE;
    case trayMessage:
        if (l == WM_LBUTTONUP || l == WM_RBUTTONUP) app->show();
        return TRUE;
    case WM_CLOSE:
        app->cancelSetup(); ShowWindow(hwnd, SW_HIDE); return TRUE;
    case WM_DESTROY:
        if (app->registration) UnregisterHotKey(hwnd, app->registration);
        Shell_NotifyIconW(NIM_DELETE, &app->icon); PostQuitMessage(0); return TRUE;
    }
    return FALSE;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR args, int) {
    HANDLE lock = CreateMutexW(nullptr, FALSE, L"Local\\Malpern.KeycapLauncher");
    if (!lock) return 1;
    if (GetLastError() == ERROR_ALREADY_EXISTS) {
        if (HWND existing = FindWindowW(L"#32770", L"Keycap Launcher")) { ShowWindow(existing, SW_RESTORE); SetForegroundWindow(existing); }
        CloseHandle(lock); return 0;
    }
    if (FAILED(OleInitialize(nullptr))) { CloseHandle(lock); return 1; }
    Launcher app;
    HWND dialog = CreateDialogParamW(instance, MAKEINTRESOURCEW(IDD_SETUP), nullptr, dialogProc, reinterpret_cast<LPARAM>(&app));
    if (dialog && (wcscmp(args, L"--background") || !app.registration)) app.show();
    MSG msg{};
    while (dialog && GetMessageW(&msg, nullptr, 0, 0) > 0) {
        if (app.capture(msg) || IsDialogMessageW(dialog, &msg)) continue;
        TranslateMessage(&msg); DispatchMessageW(&msg);
    }
    OleUninitialize(); CloseHandle(lock);
    return dialog ? 0 : 1;
}
