@echo off
chcp 65001 >nul
cd /d "%~dp0"

where flutter >nul 2>nul
if errorlevel 1 (
    echo Flutter не найден. Установите его по инструкции в README.md
    pause
    exit /b 1
)

rem Тот же ключ подписи, что и у сборок на GitHub
if not exist "%USERPROFILE%\.android" mkdir "%USERPROFILE%\.android"
copy /Y "android-signing\debug.keystore" "%USERPROFILE%\.android\debug.keystore" >nul

echo === Дописываю Android-проект ===
call flutter create --platforms=android --org com.nikolay --project-name poker_friends .
if errorlevel 1 goto fail

echo === Собираю APK (первый раз долго, 5-15 минут) ===
call flutter pub get
call flutter build apk --release
if errorlevel 1 goto fail

copy /Y "build\app\outputs\flutter-apk\app-release.apk" "poker.apk" >nul
echo.
echo Готово! Файл poker.apk лежит в этой папке.
pause
exit /b 0

:fail
echo.
echo Сборка не удалась. Скопируйте текст ошибки выше и пришлите Claude.
pause
exit /b 1
