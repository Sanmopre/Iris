@echo off
rem Measures everything Iris spends time on: it runs by itself for about ten minutes, and a page opens with the results.
rem Run it again later, with another version for example, and the page compares the two. A name for the run: performance_test.bat "--label=new trees"
rem With the files madrid_la_latina_1.zip, _2.zip and _3.zip next to this one, the test uses that part of Madrid; without them,
rem the tileset of config\sen_configuration.yaml. More options: docs, "Performance".
cd /d "%~dp0"
set "TILES="
if exist "speed-test\madrid_la_latina\tileset.json" goto found
if not exist "madrid_la_latina_*.zip" goto run
for %%n in (1 2 3) do if not exist "madrid_la_latina_%%n.zip" (echo madrid_la_latina_%%n.zip is missing next to this file& pause& exit /b 1)
echo Unpacking La Latina, about a minute...
rem (the tar of Windows: one of Git may come first on the PATH, and does not read zips)
if not exist speed-test mkdir speed-test
for %%n in (2 3 1) do "%SystemRoot%\System32\tar.exe" -xf "madrid_la_latina_%%n.zip" -C speed-test || (echo madrid_la_latina_%%n.zip could not be unpacked: download it again& pause& exit /b 1)
:found
set "TILES=--tileset=%~dp0speed-test\madrid_la_latina\tileset.json"
:run
rem With the engine's own debugger the graphics card's time can be told apart by step
set "DEBUG=-d --ignore-error-breaks"
echo Iris is measuring: leave its window in front, it closes by itself.
if exist Iris.console.exe (Iris.console.exe %DEBUG% -- --performance-test "%TILES%" %*) else (Iris.exe %DEBUG% -- --performance-test "%TILES%" %*)
if not "%errorlevel%"=="0" (echo The test did not finish, error %errorlevel%& pause)
