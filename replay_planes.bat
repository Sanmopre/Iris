@echo off
rem Replays the planes Sen recording over ether: three F-18s (rpr.Aircraft, DIS 1:2:225:1:9:1:1) flying over
rem Madrid on ig.result. Iris shows them with the external f18 model (sen_configuration.yaml: modelsPath).
rem Start it, then press Play in Iris. Close this window (or Ctrl+C) to stop.
rem Optional argument: another recording folder.

setlocal
set "SEN_RELEASE_DIR=C:\Users\molin\OneDrive\Desktop\GodotSen\sen-0.7.2-amd64-windows-msvc-19.44.35230.0-release"
set "RECORDING=C:\Users\molin\OneDrive\Desktop\sen-recordings\plane_recording"
if not "%~1"=="" set "RECORDING=%~f1"

if not exist "%SEN_RELEASE_DIR%\bin\cli_run.exe" (
  echo Sen release not found: %SEN_RELEASE_DIR%
  pause
  exit /b 1
)
if not exist "%RECORDING%\summary" (
  echo Recording not found: %RECORDING%
  pause
  exit /b 1
)

set "CONFIG=%TEMP%\iris_sen_replay_planes.yaml"
(
  echo load:
  echo   - name: ether
  echo     group: 2
  echo   - name: replayer
  echo     autoOpen: %RECORDING%
  echo     autoPlay: true
  echo     group: 3
) > "%CONFIG%"

set "PATH=%SEN_RELEASE_DIR%\bin;%PATH%"
echo Replaying %RECORDING%
"%SEN_RELEASE_DIR%\bin\cli_run.exe" "%CONFIG%"
