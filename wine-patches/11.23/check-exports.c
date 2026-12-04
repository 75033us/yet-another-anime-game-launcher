/* Load the built unix modules and look up the table DXMT asks for.
 * Usage: check-exports ntdll.so win32u.so winemac.so
 * Loads the modules only; it does not start Wine or open any window. */
#include <dlfcn.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    void **table;
    int i;

    for (i = 1; i < argc; i++)
    {
        if (!dlopen(argv[i], RTLD_NOW | RTLD_GLOBAL))
        {
            fprintf(stderr, "%s\n", dlerror());
            return 1;
        }
    }
    if (!(table = dlsym(RTLD_DEFAULT, "macdrv_functions")))
    {
        fprintf(stderr, "macdrv_functions not found\n");
        return 2;
    }
    /* slots 1 to 8 are provided, the first and the last are not */
    for (i = 0; i < 10; i++)
    {
        if (!table[i] != (i == 0 || i == 9))
        {
            fprintf(stderr, "unexpected entry %d\n", i);
            return 3;
        }
    }
    puts("macdrv_functions: found, 8 of 10 entries set as designed");
    return 0;
}
