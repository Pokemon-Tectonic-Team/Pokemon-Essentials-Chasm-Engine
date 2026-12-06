@echo off
rem Builds rxmap.exe from rxmap.cs with the compiler every Windows 10 and 11 has.
"%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /unsafe /optimize /platform:x64 /out:"%~dp0rxmap.exe" "%~dp0rxmap.cs"
