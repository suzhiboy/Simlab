# Compatibility entry point for existing local commands.
param([switch]$Vulkan, [string]$BuildDir = '.build-local/out')
& "$PSScriptRoot/verify.ps1" -BuildDir $BuildDir -Vulkan:$Vulkan
