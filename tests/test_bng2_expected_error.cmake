# Generic regression helper: runs BNG2.pl on MODEL_PATH and asserts that it
# exits with a non-zero status and emits EXPECTED_ERROR.

if(DEFINED OUTPUT_DIR)
    file(MAKE_DIRECTORY "${OUTPUT_DIR}")
    set(bng_cmd "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${MODEL_PATH}")
else()
    set(bng_cmd "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" "${MODEL_PATH}")
endif()

execute_process(
    COMMAND ${bng_cmd}
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

set(combined "${output}${error}")

if(result EQUAL 0)
    message(FATAL_ERROR "Model unexpectedly succeeded (${MODEL_PATH}). Output:\n${combined}")
endif()

if(DEFINED EXPECTED_ERROR AND NOT EXPECTED_ERROR STREQUAL "")
    string(FIND "${combined}" "${EXPECTED_ERROR}" err_index)
    if(err_index EQUAL -1)
        message(FATAL_ERROR "Expected diagnostic '${EXPECTED_ERROR}' missing. Output:\n${combined}")
    endif()
endif()
