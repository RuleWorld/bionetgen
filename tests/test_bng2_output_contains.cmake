# Generic regression helper: runs BNG2.pl on MODEL_PATH, asserts exit 0,
# optionally checks stdout/stderr for EXPECTED_OUTPUT / FORBIDDEN_OUTPUT,
# and optionally checks that EXPECTED_FILE exists and is non-empty.

if(DEFINED REQUIRE_RUN_NETWORK AND NOT EXISTS "${REQUIRE_RUN_NETWORK}")
    message(STATUS "Skipping test: run_network not built at ${REQUIRE_RUN_NETWORK}")
    return()
endif()

get_filename_component(output_dir "${OUTPUT_DIR}" ABSOLUTE)
file(MAKE_DIRECTORY "${output_dir}")

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${output_dir}" "${MODEL_PATH}"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

set(combined "${output}${error}")

if(NOT result EQUAL 0)
    message(FATAL_ERROR "Model failed with ${result} (${MODEL_PATH}). Output:\n${combined}")
endif()

if(DEFINED EXPECTED_OUTPUT AND NOT EXPECTED_OUTPUT STREQUAL "")
    string(FIND "${combined}" "${EXPECTED_OUTPUT}" idx)
    if(idx EQUAL -1)
        message(FATAL_ERROR "Expected output '${EXPECTED_OUTPUT}' not found. Output:\n${combined}")
    endif()
endif()

if(DEFINED FORBIDDEN_OUTPUT AND NOT FORBIDDEN_OUTPUT STREQUAL "")
    string(FIND "${combined}" "${FORBIDDEN_OUTPUT}" bad_idx)
    if(NOT bad_idx EQUAL -1)
        message(FATAL_ERROR "Forbidden output '${FORBIDDEN_OUTPUT}' unexpectedly found. Output:\n${combined}")
    endif()
endif()

if(DEFINED EXPECTED_FILE AND NOT EXPECTED_FILE STREQUAL "")
    set(target_file "${output_dir}/${EXPECTED_FILE}")
    if(NOT EXISTS "${target_file}")
        message(FATAL_ERROR "Expected output file was not created: ${target_file}")
    endif()
    file(SIZE "${target_file}" fsize)
    if(fsize EQUAL 0)
        message(FATAL_ERROR "Expected output file is empty: ${target_file}")
    endif()
endif()
