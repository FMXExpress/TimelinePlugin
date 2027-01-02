@echo off
setlocal
pushd "%~dp0.."
if not exist build mkdir build
dcc32 -B -Q -Ebuild -N0build Tests\MotionTests.dpr || goto fail
build\MotionTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionPresetTests.dpr || goto fail
build\MotionPresetTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionClipTests.dpr || goto fail
build\MotionClipTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionAudioTests.dpr || goto fail
build\MotionAudioTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionExportTests.dpr || goto fail
build\MotionExportTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionGIFTests.dpr || goto fail
build\MotionGIFTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionShapeTests.dpr || goto fail
build\MotionShapeTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionSceneTests.dpr || goto fail
build\MotionSceneTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionPropertyTests.dpr || goto fail
build\MotionPropertyTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionAVITests.dpr || goto fail
build\MotionAVITests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionHTMLTests.dpr || goto fail
build\MotionHTMLTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionSymbolTests.dpr || goto fail
build\MotionSymbolTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionFMXTests.dpr || goto fail
build\MotionFMXTests.exe || goto fail
dcc32 -B -Q -Ebuild -N0build Tests\MotionHarness.dpr || goto fail
build\MotionHarness.exe -test || goto fail
dcc32 -B -Q -Ebuild -N0build Demo\MotionBall.dpr || goto fail
msbuild TimeLinePlugin.dproj /t:Build /p:Config=Debug /p:Platform=Win32 || goto fail
popd
exit /b 0
:fail
popd
exit /b 1
