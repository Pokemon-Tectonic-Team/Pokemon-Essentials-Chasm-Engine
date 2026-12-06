/* Runs rxmap.rb on the game's Ruby library, both found beside this executable, passing on its
 * arguments: git's filter can't count on Ruby being installed. build.sh builds it for Windows and
 * Linux. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <limits.h>
#include <unistd.h>
#endif

/* Declared here rather than from ruby.h, so building needs no Ruby headers */
void ruby_sysinit(int *argc, char ***argv);
void ruby_init_stack(void *address);
void ruby_init(void);
void *ruby_options(int argc, char **argv);
int ruby_run_node(void *node);

static void fail_to_find_folder(void)
{
    fputs("rxmap: can't find its own folder\n", stderr);
    exit(1);
}

/* The folder holding this executable, with a trailing separator, in UTF-8 as Ruby takes paths */
static char *own_folder(void)
{
#ifdef _WIN32
    static wchar_t wide[32768];
    static char path[3 * 32768];
    DWORD length = GetModuleFileNameW(NULL, wide, sizeof wide / sizeof *wide);
    if (length == 0 || length == sizeof wide / sizeof *wide) fail_to_find_folder();
    if (!WideCharToMultiByte(CP_UTF8, 0, wide, -1, path, sizeof path, NULL, NULL)) fail_to_find_folder();
    *(strrchr(path, '\\') + 1) = '\0';
#else
    static char path[PATH_MAX];
    ssize_t length = readlink("/proc/self/exe", path, sizeof path - 1);
    if (length < 0 || length == sizeof path - 1) fail_to_find_folder();
    path[length] = '\0';
    *(strrchr(path, '/') + 1) = '\0';
#endif
    return path;
}

/* Ruby's main, as in its main.c */
int main(int argc, char **argv)
{
    /* On Windows this replaces argc and argv with the process's command line, in UTF-8 */
    ruby_sysinit(&argc, &argv);

    const char *folder = own_folder();
    char *script = malloc(strlen(folder) + sizeof "rxmap.rb");
    strcat(strcpy(script, folder), "rxmap.rb");

    /* Never freed: Ruby keeps its arguments until the process ends */
    int ruby_argc = argc + 2;
    char **ruby_args = malloc(sizeof *ruby_args * (ruby_argc + 1));
    ruby_args[0] = "rxmap";
    /* The library has no standard library beside it, so no RubyGems, and no RUBYOPT from the user */
    ruby_args[1] = "--disable=all";
    ruby_args[2] = script;
    memcpy(ruby_args + 3, argv + 1, sizeof *argv * (argc - 1));
    ruby_args[ruby_argc] = NULL;

    /* Ruby's garbage collector scans the stack from here */
    void *stack_start;
    ruby_init_stack(&stack_start);
    ruby_init();
    return ruby_run_node(ruby_options(ruby_argc, ruby_args));
}
