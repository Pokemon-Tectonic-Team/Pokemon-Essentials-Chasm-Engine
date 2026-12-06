// Runs rxmap.rb on the game's Ruby DLL, both found beside this executable, passing on its
// arguments: on Windows, git's filter can't count on Ruby being installed. build.cmd builds it.
// C# 5, the newest the .NET Framework's own compiler takes.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

static class RxMapLauncher
{
    const string Ruby = "x64-msvcrt-ruby310.dll";

    [DllImport(Ruby, CallingConvention = CallingConvention.Cdecl)]
    static extern unsafe void ruby_sysinit(int* argc, byte*** argv);

    [DllImport(Ruby, CallingConvention = CallingConvention.Cdecl)]
    static extern unsafe void ruby_init_stack(void* address);

    [DllImport(Ruby, CallingConvention = CallingConvention.Cdecl)]
    static extern void ruby_init();

    [DllImport(Ruby, CallingConvention = CallingConvention.Cdecl)]
    static extern unsafe IntPtr ruby_options(int argc, byte** argv);

    [DllImport(Ruby, CallingConvention = CallingConvention.Cdecl)]
    static extern int ruby_run_node(IntPtr node);

    // Ruby's main, as in its main.c
    static unsafe int Main(string[] args)
    {
        string[] rubyArgs = new string[args.Length + 3];
        rubyArgs[0] = "rxmap";
        // The DLL has no standard library beside it, so no RubyGems, and no RUBYOPT from the user
        rubyArgs[1] = "--disable=all";
        rubyArgs[2] = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "rxmap.rb");
        Array.Copy(args, 0, rubyArgs, 3, args.Length);

        // On Windows this replaces them with the process's command line, which isn't Ruby's
        int argc = 0;
        byte** argv = null;
        ruby_sysinit(&argc, &argv);

        // Ruby's garbage collector scans the stack from here
        IntPtr stackStart;
        ruby_init_stack(&stackStart);
        ruby_init();
        return ruby_run_node(ruby_options(rubyArgs.Length, Utf8Strings(rubyArgs)));
    }

    // Never freed: Ruby keeps its arguments until the process ends
    static unsafe byte** Utf8Strings(string[] strings)
    {
        byte** array = (byte**)Marshal.AllocHGlobal(IntPtr.Size * (strings.Length + 1));
        for (int i = 0; i < strings.Length; i++)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(strings[i]);
            byte* copy = (byte*)Marshal.AllocHGlobal(bytes.Length + 1);
            Marshal.Copy(bytes, 0, (IntPtr)copy, bytes.Length);
            copy[bytes.Length] = 0;
            array[i] = copy;
        }
        array[strings.Length] = null;
        return array;
    }
}
