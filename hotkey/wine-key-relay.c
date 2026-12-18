/* Minimal keyboard relay using only Win32 APIs. The 64-bit INPUT layout is fixed by Win32. */
typedef unsigned int DWORD;
typedef unsigned short WORD;
typedef unsigned long long QWORD;
typedef void *HANDLE;
typedef int BOOL;

typedef struct {
    WORD virtual_key;
    WORD scan_code;
    DWORD flags;
    DWORD time;
    QWORD extra_info;
} KeyboardInput;

typedef struct {
    DWORD type;
    union {
        KeyboardInput keyboard;
        QWORD alignment_and_size[4];
    } data;
} Input;

_Static_assert(sizeof(Input) == 40, "Win64 INPUT must be 40 bytes");

extern HANDLE GetStdHandle(DWORD id);
extern BOOL ReadFile(HANDLE handle, void *buffer, DWORD size, DWORD *read, void *overlapped);
extern BOOL WriteFile(HANDLE handle, const void *buffer, DWORD size, DWORD *written, void *overlapped);
extern DWORD SendInput(DWORD count, const Input *input, int size);
extern void ExitProcess(DWORD code);

void main(void) {
    HANDLE in = GetStdHandle((DWORD)-10);
    HANDLE out = GetStdHandle((DWORD)-11);
    DWORD bytes = 0;
    char command;
    int held = 0;
    Input event;
    event.type = 1;
    event.data.keyboard.virtual_key = 0xa2;  /* VK_LCONTROL */
    event.data.keyboard.scan_code = 0x1d;
    event.data.keyboard.time = 0;
    event.data.keyboard.extra_info = 0;
    while (ReadFile(in, &command, 1, &bytes, 0) && bytes == 1) {
        if (command == 'q') break;
        if (command != 'd' && command != 'u') continue;
        event.data.keyboard.flags = command == 'u' ? 2 : 0;
        char result = SendInput(1, &event, sizeof(event)) == 1 ? '1' : '0';
        if (result == '1') held = command == 'd';
        WriteFile(out, &result, 1, &bytes, 0);
    }
    if (held) {
        event.data.keyboard.flags = 2;
        SendInput(1, &event, sizeof(event));
    }
    ExitProcess(0);
}
