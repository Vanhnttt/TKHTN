@echo off
setlocal
echo ========================================================
echo   dmacopy_ip - Vivado XSim Behavioral Simulation Runner
echo ========================================================

set "VIVADO_BIN=C:\Users\5560\Downloads\apphoctap\Vivado\2022.2\bin"
if not exist "%VIVADO_BIN%\xvlog.bat" (
    for %%D in (C D E) do (
        if exist "%%D:\Xilinx\Vivado\2022.2\bin\xvlog.bat" set "VIVADO_BIN=%%D:\Xilinx\Vivado\2022.2\bin"
    )
)

if not exist "%VIVADO_BIN%\xvlog.bat" (
    echo [ERROR] Vivado xvlog.bat not found. Please set VIVADO_BIN in RUN_SIM.bat.
    pause
    exit /b 1
)

if not exist sim_work mkdir sim_work
pushd sim_work

call "%VIVADO_BIN%\xvlog.bat" "..\src\bram_tdp.v" "..\src\dmacopy_engine.v" "..\src\dmacopy_ip.v" "..\tb\tb_dmacopy_ip.v"
if errorlevel 1 goto :fail

call "%VIVADO_BIN%\xelab.bat" -debug typical tb_dmacopy_ip -s sim_dmacopy
if errorlevel 1 goto :fail

call "%VIVADO_BIN%\xsim.bat" sim_dmacopy -runall
if errorlevel 1 goto :fail

popd
echo.
echo [DONE] Simulation completed successfully.
pause
exit /b 0

:fail
popd
echo.
echo [ERROR] Simulation failed!
pause
exit /b 1
