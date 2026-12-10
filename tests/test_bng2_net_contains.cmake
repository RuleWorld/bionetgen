# Generic regression helper: runs BNG2.pl on MODEL_PATH, checks exit 0, and
# verifies EXPECTED_MARKER is present (and FORBIDDEN_MARKER, if set, is absent)
# in the generated .net file.

get_filename_component(model_name "${MODEL_PATH}" NAME_WE)
get_filename_component(output_dir "${OUTPUT_PATH}" DIRECTORY)
file(MAKE_DIRECTORY "${output_dir}")

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${output_dir}" "${MODEL_PATH}"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

if(NOT result EQUAL 0)
    message(FATAL_ERROR "Model failed with ${result} (${MODEL_PATH}). Output:\n${output}${error}")
endif()

set(network_path "${output_dir}/${model_name}.net")
if(NOT EXISTS "${network_path}")
    message(FATAL_ERROR "Expected network output was not created: ${network_path}")
endif()

file(READ "${network_path}" network)

if(DEFINED EXPECTED_MARKER AND NOT EXPECTED_MARKER STREQUAL "")
    string(FIND "${network}" "${EXPECTED_MARKER}" idx)
    if(idx EQUAL -1)
        message(FATAL_ERROR "Expected marker '${EXPECTED_MARKER}' not found in ${network_path}:\n${network}")
    endif()
endif()

if(DEFINED EXPECTED_MARKERS AND NOT EXPECTED_MARKERS STREQUAL "")
    foreach(marker IN LISTS EXPECTED_MARKERS)
        string(FIND "${network}" "${marker}" idx)
        if(idx EQUAL -1)
            message(FATAL_ERROR "Expected marker '${marker}' not found in ${network_path}:\n${network}")
        endif()
    endforeach()
endif()

if(DEFINED FORBIDDEN_MARKER AND NOT FORBIDDEN_MARKER STREQUAL "")
    string(FIND "${network}" "${FORBIDDEN_MARKER}" bad_idx)
    if(NOT bad_idx EQUAL -1)
        message(FATAL_ERROR "Forbidden marker '${FORBIDDEN_MARKER}' unexpectedly found in ${network_path}:\n${network}")
    endif()
endif()
