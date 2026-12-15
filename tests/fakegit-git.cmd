@echo off
echo %* | findstr /c:"symbolic-ref" >nul && (echo main& exit /b 0)
echo %* | findstr /c:"--git-dir" >nul && (echo .git& exit /b 0)
echo %* | findstr /c:"--show-toplevel" >nul && (echo C:/Users/example& exit /b 0)
echo %* | findstr /c:"--porcelain" >nul && (echo  M a.txt& echo ?? b.txt& echo A  c.txt& exit /b 0)
echo %* | findstr /c:"--count" >nul && (exit /b 128)
echo %* | findstr /c:"log -1" >nul && (echo 3 hours ago& exit /b 0)
echo %* | findstr /c:"rev-parse HEAD" >nul && (echo abc123& exit /b 0)
exit /b 1