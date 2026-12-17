@echo off
setlocal
pushd "%~dp0carevora-backend"
call "%~dp0carevora-backend\gradlew.bat" %*
set EXIT_CODE=%ERRORLEVEL%
popd
exit /b %EXIT_CODE%
