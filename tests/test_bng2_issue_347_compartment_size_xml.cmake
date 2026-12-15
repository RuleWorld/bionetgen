# Regression test for issue #347: Compartment::toXML preserves sizeParameter
# for parameter-backed compartment sizes and sizeExpression for parameter-
# dependent arithmetic expressions, while keeping numeric size and omitting
# provenance attributes for plain numeric or constant-only sizes.

file(MAKE_DIRECTORY "${OUTPUT_DIR}")

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${MODEL_PATH}"
    WORKING_DIRECTORY "${OUTPUT_DIR}"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

if(NOT result EQUAL 0)
    message(FATAL_ERROR "BNG2 failed on issue #347 fixture with ${result}:\n${output}${error}")
endif()

set(xml_path "${OUTPUT_DIR}/issue_347_compartment_size_xml.xml")
if(NOT EXISTS "${xml_path}")
    message(FATAL_ERROR "Expected XML output was not created: ${xml_path}")
endif()

file(READ "${xml_path}" xml)

set(expected_tags
    "<compartment id=\"c_param\" spatialDimensions=\"3\" size=\"2\" sizeParameter=\"Vc\"/>"
    "<compartment id=\"pm\" spatialDimensions=\"2\" size=\"3\" sizeParameter=\"Am\" outside=\"c_param\"/>"
    "<compartment id=\"c_cexpr\" spatialDimensions=\"3\" size=\"4\" sizeParameter=\"Vdouble\"/>"
    "<compartment id=\"c_expr\" spatialDimensions=\"3\" size=\"4\" sizeExpression=\"2*Vc\"/>"
    "<compartment id=\"c_num\" spatialDimensions=\"3\" size=\"5\"/>"
    "<compartment id=\"c_const\" spatialDimensions=\"3\" size=\"6\"/>"
)

foreach(tag IN LISTS expected_tags)
    string(FIND "${xml}" "${tag}" idx)
    if(idx EQUAL -1)
        message(FATAL_ERROR "Expected compartment tag missing:\n  ${tag}\nActual XML:\n${xml}")
    endif()
endforeach()
