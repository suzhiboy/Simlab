# Compile a private copy so the debugger always sees the compiler's input.
file(MAKE_DIRECTORY "${OUT}/source" "${WORK}")
get_filename_component(name "${SOURCE}" NAME_WE)
set(src "${WORK}/${name}.c")
set(elf "${WORK}/${name}.elf")
set(bin "${WORK}/${name}.bin")
configure_file("${SOURCE}" "${src}" COPYONLY)
file(SHA256 "${src}" before)
if(CC MATCHES "clang")
    set(target --target=arm-none-eabi -fuse-ld=lld -gdwarf-5)
else()
    set(target -gdwarf-4)
endif()
execute_process(COMMAND "${CC}" ${target} -std=c11 -mcpu=cortex-m3 -mthumb -Og -g3
    -ffreestanding -fno-builtin -fno-common -fno-stack-protector -fno-unwind-tables
    -fno-asynchronous-unwind-tables -fdata-sections -ffunction-sections -nostdlib
    -Wl,--gc-sections -Wl,--build-id=none -T "${LINKER}" "${name}.c" -o "${elf}"
    WORKING_DIRECTORY "${WORK}" COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND "${OBJCOPY}" -O binary "${elf}" "${bin}" COMMAND_ERROR_IS_FATAL ANY)
file(SHA256 "${src}" after)
if(NOT before STREQUAL after)
    message(FATAL_ERROR "Source changed while compiling ${name}")
endif()
file(SHA256 "${elf}" hash)
set(manifest "${WORK}/${name}.build.json")
file(WRITE "${manifest}" "{\"elf_sha256\":\"${hash}\",\"source_sha256\":{\"${name}.c\":\"${before}\"}}")
if(PYTHON)
    execute_process(COMMAND "${PYTHON}" "${CMAKE_CURRENT_LIST_DIR}/make_debug_symbols.py"
        "${elf}" --bin "${bin}" --source-root "${WORK}" --manifest "${manifest}"
        --output "${WORK}/${name}.debug.json" COMMAND_ERROR_IS_FATAL ANY)
    file(COPY_FILE "${WORK}/${name}.debug.json" "${OUT}/${name}.debug.json")
endif()
file(COPY_FILE "${src}" "${OUT}/source/${name}.c")
file(COPY_FILE "${elf}" "${OUT}/${name}.elf")
file(COPY_FILE "${bin}" "${OUT}/${name}.bin")
