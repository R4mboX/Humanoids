// Credential Manager adapter for the Windows game. Only the operation and
// environment travel on the command line. The key travels through a pipe.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wincred.h>
#include <stdio.h>
#include <wchar.h>
#include <string.h>

enum { KEY_LENGTH = 64 };

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    wchar_t scoped[96];
    wchar_t *target;
    if (!strcmp(argv[2], "live")) target = L"Humanoids/humanoids.r4server.eu";
    else if (!strcmp(argv[2], "local")) target = L"Humanoids/local-test";
    else {
        if (strlen(argv[2]) != 64 || strspn(argv[2], "0123456789abcdef") != 64) return 2;
        if (swprintf(scoped, 96, L"Humanoids/server/%hs", argv[2]) < 0) return 2;
        target = scoped;
    }
    if (!strcmp(argv[1], "lookup")) {
        PCREDENTIALW item;
        if (!CredReadW(target, CRED_TYPE_GENERIC, 0, &item))
            return GetLastError() == ERROR_NOT_FOUND ? 0 : 1;
        int ok = item->CredentialBlobSize == KEY_LENGTH &&
                 fwrite(item->CredentialBlob, 1, KEY_LENGTH, stdout) == KEY_LENGTH;
        CredFree(item);
        return ok ? 0 : 1;
    }
    if (!strcmp(argv[1], "clear"))
        return CredDeleteW(target, CRED_TYPE_GENERIC, 0) || GetLastError() == ERROR_NOT_FOUND ? 0 : 1;
    if (strcmp(argv[1], "store")) return 2;
    char data[KEY_LENGTH + 1] = {0};
    if (fread(data, 1, KEY_LENGTH, stdin) != KEY_LENGTH ||
        strspn(data, "0123456789abcdef") != KEY_LENGTH) return 2;
    CREDENTIALW item = {
        .Type = CRED_TYPE_GENERIC, .TargetName = target, .UserName = L"Humanoids",
        .CredentialBlob = (LPBYTE)data, .CredentialBlobSize = KEY_LENGTH,
        .Persist = CRED_PERSIST_LOCAL_MACHINE
    };
    BOOL ok = CredWriteW(&item, 0);
    SecureZeroMemory(data, sizeof data);
    return ok ? 0 : 1;
}
