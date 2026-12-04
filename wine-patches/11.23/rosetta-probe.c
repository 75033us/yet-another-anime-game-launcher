/* rosetta-probe.c - which of the CrossOver signal-handling hacks that are not
 * ported to 11.23 still describe a real behaviour of this Mac's Rosetta?
 * Plain x86_64 program, no Wine involved.
 *
 * Build and run:  clang -arch x86_64 -Wall -Werror -o rosetta-probe rosetta-probe.c
 *                 ./rosetta-probe
 */
#define _XOPEN_SOURCE 600
#define _DARWIN_C_SOURCE
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/ucontext.h>
#include <unistd.h>

static sigjmp_buf resume;
static volatile unsigned int saved_mxcsr, live_mxcsr;

static void on_illegal( int sig )
{
    siglongjmp( resume, 1 );
}

static void on_signal( int sig, siginfo_t *info, void *context )
{
    ucontext_t *uc = context;
    unsigned int mxcsr;

    __asm__ volatile( "stmxcsr %0" : "=m" (mxcsr) );
    live_mxcsr = mxcsr;
    saved_mxcsr = uc->uc_mcontext->__fs.__fpu_mxcsr;
}

/* CW hack 23427: XGETBV with ecx=0 */
static void probe_xgetbv(void)
{
    unsigned int lo = 0, hi = 0;

    if (sigsetjmp( resume, 1 ))
    {
        puts( "xgetbv:  illegal instruction (hack 23427 is still relevant)" );
        return;
    }
    __asm__ volatile( "xgetbv" : "=a" (lo), "=d" (hi) : "c" (0) );
    printf( "xgetbv:  runs, xcr0 = %#x:%#x\n", hi, lo );
}

/* CW hack 20186: the CET instruction RDSSPD, which should act as a no-op */
static void probe_rdsspd(void)
{
    unsigned int value = 0;

    if (sigsetjmp( resume, 1 ))
    {
        puts( "rdsspd:  illegal instruction (hack 20186 is still relevant)" );
        return;
    }
    __asm__ volatile( ".byte 0xf3, 0x0f, 0x1e, 0xc8" : "+a" (value) );
    puts( "rdsspd:  runs" );
}

/* Wine bug 56441: the x87 FNDISI instruction */
static void probe_fndisi(void)
{
    if (sigsetjmp( resume, 1 ))
    {
        puts( "fndisi:  illegal instruction (the bug 56441 hack is still relevant)" );
        return;
    }
    __asm__ volatile( ".byte 0xdb, 0xe1" );
    puts( "fndisi:  runs" );
}

/* CW hacks 24256 and 24265: MXCSR as seen in a signal context */
static void probe_mxcsr( const char *name, int with_syscall )
{
    unsigned int wanted = 0x9fc0, before = 0x1f80, after = 0;
    struct sigaction act;

    memset( &act, 0, sizeof(act) );
    act.sa_sigaction = on_signal;
    act.sa_flags = SA_SIGINFO;
    sigaction( with_syscall ? SIGSYS : SIGUSR1, &act, NULL );
    saved_mxcsr = live_mxcsr = 0;
    __asm__ volatile( "ldmxcsr %0" : : "m" (wanted) );
    if (with_syscall)
    {
        /* a system call number that does not exist raises SIGSYS */
        unsigned long long number = 0xffff;
        __asm__ volatile( "syscall" : "+a" (number) : : "rcx", "r11", "memory" );
    }
    else raise( SIGUSR1 );
    __asm__ volatile( "stmxcsr %0" : "=m" (after) );
    __asm__ volatile( "ldmxcsr %0" : : "m" (before) );
    printf( "mxcsr %s: set %#x, in context %#x, in handler %#x, after return %#x\n",
            name, wanted, saved_mxcsr, live_mxcsr, after );
}

int main(void)
{
    int translated = 0;
    size_t size = sizeof(translated);

    if (sysctlbyname( "sysctl.proc_translated", &translated, &size, NULL, 0 )) translated = 0;
    printf( "running under Rosetta: %d\n", translated );
    signal( SIGILL, on_illegal );
    probe_rdsspd();
    probe_xgetbv();
    probe_fndisi();
    probe_mxcsr( "(signal) ", 0 );
    probe_mxcsr( "(syscall)", 1 );
    return 0;
}
