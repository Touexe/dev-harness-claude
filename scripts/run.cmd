@echo off
rem Run a harness script from PowerShell or CMD.   usage: scripts\run <script> [args]   e.g. scripts\run gate
rem Plain `bash` in PowerShell is usually WSL, a different system without your Windows tools. This finds Git Bash.
setlocal
set "GITBASH=%CLAUDE_CODE_GIT_BASH_PATH%"
if defined GITBASH if exist "%GITBASH%" goto run
for /f "delims=" %%G in ('where git 2^>nul') do if exist "%%~dpG..\bin\bash.exe" set "GITBASH=%%~dpG..\bin\bash.exe" & goto run
for %%D in ("%ProgramFiles%\Git" "%LocalAppData%\Programs\Git") do if exist "%%~D\bin\bash.exe" set "GITBASH=%%~D\bin\bash.exe" & goto run
echo Git Bash not found. Install Git for Windows: https://git-scm.com/downloads/win
exit /b 2
:run
if not exist "%~dp0%~1.sh" (
  echo usage: scripts\run ^<script^> [args]   scripts:
  for %%S in ("%~dp0*.sh") do if /i not "%%~nS"=="py" echo   %%~nS
  exit /b 2
)
"%GITBASH%" -c "s=$1; shift; exec bash \"$(cygpath -u \"$s\")\" \"$@\"" run "%~dp0%~1.sh" %2 %3 %4 %5 %6 %7 %8 %9
exit /b %ERRORLEVEL%
