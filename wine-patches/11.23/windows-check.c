/* windows-check.c - a console program for the built Wine, compiled by
 * smoke-test.sh for i386 and x86_64.  It runs code it rewrites itself, and code
 * that it writes into another process and then rewrites there.
 */
#include <windows.h>
#include <stdio.h>
#include <string.h>

/* mov eax, value; then "ret", or "ret 4" for a 32-bit thread entry point */
static SIZE_T make_code( unsigned char *code, unsigned int value, BOOL thread_entry )
{
    code[0] = 0xb8;
    memcpy( code + 1, &value, 4 );
    if (thread_entry && sizeof(void *) == 4)
    {
        code[5] = 0xc2;
        code[6] = 0x04;
        code[7] = 0x00;
        return 8;
    }
    code[5] = 0xc3;
    return 6;
}

static BOOL check_own_code(void)
{
    unsigned char *code = VirtualAlloc( NULL, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE );
    unsigned int i;

    if (!code) return FALSE;
    for (i = 0; i < 1000; i++)
    {
        make_code( code, i, FALSE );
        if (((unsigned int (*)(void))code)() != i) return FALSE;
    }
    return TRUE;
}

static BOOL run_in_child( HANDLE process )
{
    unsigned char buffer[8], *code;
    unsigned int i;

    code = VirtualAllocEx( process, NULL, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE );
    if (!code) return FALSE;
    for (i = 0; i < 20; i++)
    {
        SIZE_T size = make_code( buffer, i, TRUE );
        DWORD result = ~0u;
        HANDLE thread;

        if (!WriteProcessMemory( process, code, buffer, size, NULL )) return FALSE;
        thread = CreateRemoteThread( process, NULL, 0, (LPTHREAD_START_ROUTINE)(void *)code, NULL, 0, NULL );
        if (!thread) return FALSE;
        if (WaitForSingleObject( thread, 10000 ) != WAIT_OBJECT_0) return FALSE;
        GetExitCodeThread( thread, &result );
        CloseHandle( thread );
        if (result != i)
        {
            printf( "round %u returned %lu\n", i, result );
            return FALSE;
        }
    }
    return TRUE;
}

static BOOL check_other_process(void)
{
    char path[MAX_PATH], command[MAX_PATH + 16];
    STARTUPINFOA startup = { sizeof(startup) };
    PROCESS_INFORMATION child;
    BOOL ok;

    if (!GetModuleFileNameA( NULL, path, sizeof(path) )) return FALSE;
    snprintf( command, sizeof(command), "\"%s\" wait", path );
    if (!CreateProcessA( path, command, NULL, NULL, FALSE, 0, NULL, NULL, &startup, &child )) return FALSE;
    ok = run_in_child( child.hProcess );
    TerminateProcess( child.hProcess, 0 );
    WaitForSingleObject( child.hProcess, 10000 );
    CloseHandle( child.hThread );
    CloseHandle( child.hProcess );
    return ok;
}

int main( int argc, char **argv )
{
    BOOL own, other;

    if (argc > 1 && !strcmp( argv[1], "wait" ))
    {
        Sleep( 60000 );
        return 0;
    }
    printf( "%u-bit program\n", (unsigned int)sizeof(void *) * 8 );
    own = check_own_code();
    printf( "rewritten code in this process: %s\n", own ? "ok" : "FAILED" );
    fflush( stdout );
    other = check_other_process();
    printf( "code rewritten in another process: %s\n", other ? "ok" : "FAILED" );
    return own && other ? 0 : 1;
}
