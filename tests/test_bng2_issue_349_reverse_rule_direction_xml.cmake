# Regression test for issue #349:
# 1. writeXML marks the reverse half of a reversible rule with direction="-1".
# 2. A unidirectional rule explicitly labelled _reverse_R does NOT get
#    direction="-1" and emits a warning about the reserved '_reverse_' prefix.

file(MAKE_DIRECTORY "${OUTPUT_DIR}")

# Case 1: reversible rule
execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${REVERSIBLE_MODEL_PATH}"
    WORKING_DIRECTORY "${OUTPUT_DIR}"
    RESULT_VARIABLE rev_result
    OUTPUT_VARIABLE rev_output
    ERROR_VARIABLE rev_error
)

if(NOT rev_result EQUAL 0)
    message(FATAL_ERROR "BNG2 failed on reversible fixture with ${rev_result}:\n${rev_output}${rev_error}")
endif()

string(FIND "${rev_output}${rev_error}" "reserved prefix '_reverse_'" rev_warn_idx)
if(NOT rev_warn_idx EQUAL -1)
    message(FATAL_ERROR "Unexpected reserved-prefix warning on reversible rule:\n${rev_output}${rev_error}")
endif()

set(rev_xml_path "${OUTPUT_DIR}/issue_349_reversible_arrhenius.xml")
if(NOT EXISTS "${rev_xml_path}")
    message(FATAL_ERROR "Expected XML output was not created: ${rev_xml_path}")
endif()

file(READ "${rev_xml_path}" rev_xml)

string(FIND "${rev_xml}" "<ReactionRule id=\"RR1\" name=\"R\" symmetry_factor=\"1\">" rev_rr1_idx)
if(rev_rr1_idx EQUAL -1)
    message(FATAL_ERROR "Expected forward ReactionRule tag missing in reversible XML:\n${rev_xml}")
endif()

string(FIND "${rev_xml}" "<ReactionRule id=\"RR2\" name=\"_reverse_R\" direction=\"-1\" symmetry_factor=\"1\">" rev_rr2_idx)
if(rev_rr2_idx EQUAL -1)
    message(FATAL_ERROR "Expected reverse ReactionRule with direction=\"-1\" missing in reversible XML:\n${rev_xml}")
endif()

# Case 2: unidirectional pair with explicit _reverse_R label
execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${PAIR_MODEL_PATH}"
    WORKING_DIRECTORY "${OUTPUT_DIR}"
    RESULT_VARIABLE pair_result
    OUTPUT_VARIABLE pair_output
    ERROR_VARIABLE pair_error
)

if(NOT pair_result EQUAL 0)
    message(FATAL_ERROR "BNG2 failed on pair fixture with ${pair_result}:\n${pair_output}${pair_error}")
endif()

string(FIND "${pair_output}${pair_error}" "Reaction rule label '_reverse_R' begins with reserved prefix '_reverse_'." pair_warn_idx)
if(pair_warn_idx EQUAL -1)
    message(FATAL_ERROR "Expected reserved-prefix warning missing on pair fixture:\n${pair_output}${pair_error}")
endif()

set(pair_xml_path "${OUTPUT_DIR}/issue_349_pair_arrhenius.xml")
if(NOT EXISTS "${pair_xml_path}")
    message(FATAL_ERROR "Expected XML output was not created: ${pair_xml_path}")
endif()

file(READ "${pair_xml_path}" pair_xml)

string(FIND "${pair_xml}" "<ReactionRule id=\"RR1\" name=\"R\" symmetry_factor=\"1\">" pair_rr1_idx)
if(pair_rr1_idx EQUAL -1)
    message(FATAL_ERROR "Expected RR1 tag missing in pair XML:\n${pair_xml}")
endif()

string(FIND "${pair_xml}" "<ReactionRule id=\"RR2\" name=\"_reverse_R\" symmetry_factor=\"1\">" pair_rr2_idx)
if(pair_rr2_idx EQUAL -1)
    message(FATAL_ERROR "Expected RR2 tag without direction=\"-1\" missing in pair XML:\n${pair_xml}")
endif()

string(FIND "${pair_xml}" "direction=\"-1\"" pair_dir_idx)
if(NOT pair_dir_idx EQUAL -1)
    message(FATAL_ERROR "Unidirectional _reverse_R rule unexpectedly has direction=\"-1\" in pair XML:\n${pair_xml}")
endif()
