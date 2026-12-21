# Regression test for issue #392:
#   Case 1: two rules with different tfun() tables must not be merged as duplicates
#   Case 2: literal 0.0 in an expression with tfun() must not be overwritten
#   Case 3: two tfun() calls in one expression must not be swapped
#   Case 4: tfun() in the parameters block must be rejected with a clear error
#   Case 5: expression index in tfun() (e.g. dose + 1, time + 1) must be rejected cleanly

file(MAKE_DIRECTORY "${OUTPUT_DIR}")

# Helper linear .tfun files
file(WRITE "${OUTPUT_DIR}/f1.tfun" "# time f1\n0 0\n1 10\n2 20\n100 1000\n")
file(WRITE "${OUTPUT_DIR}/f2.tfun" "# time f2\n0 0\n1 20\n2 40\n100 2000\n")
file(WRITE "${OUTPUT_DIR}/A.tfun" "# time A\n0 0\n1 10\n2 20\n100 1000\n")
file(WRITE "${OUTPUT_DIR}/B.tfun" "# time B\n0 0\n1 20\n2 40\n100 2000\n")

# --- Cases 1, 2, 3 (network generation check) ---
file(WRITE "${OUTPUT_DIR}/cases_1_2_3.bngl" [=[
begin model
begin parameters
  dose 0.3
end parameters
begin molecule types
  A1()
  A2()
  A3()
  A4()
end molecule types
begin seed species
  A1() 0
  A2() 0
  A3() 0
  A4() 0
end seed species
begin observables
  Molecules A1tot A1()
end observables
begin functions
  f1() = tfun("f1.tfun", time)
  f2() = tfun("f2.tfun", time)
  f_zero() = max(0.0, tfun("f1.tfun", time) - 15)
  f_ratio() = (tfun("B.tfun", time) + 1)/(tfun("A.tfun", time) + 1)
  f_param() = tfun("f1.tfun", dose)
end functions
begin reaction rules
  0 -> A1() f1()
  0 -> A1() f2()
  0 -> A2() f_zero()
  0 -> A3() f_ratio()
  0 -> A4() f_param()
end reaction rules
end model
generate_network({overwrite=>1})
]=])

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${OUTPUT_DIR}/cases_1_2_3.bngl"
    WORKING_DIRECTORY "${OUTPUT_DIR}"
    RESULT_VARIABLE rc123
    OUTPUT_VARIABLE out123
    ERROR_VARIABLE err123
)
if(NOT rc123 EQUAL 0)
    message(FATAL_ERROR "Cases 1-3 failed with rc=${rc123}:\n${out123}${err123}")
endif()
if("${out123}${err123}" MATCHES "Duplicate of rxn")
    message(FATAL_ERROR "Case 1 erroneously warned 'Duplicate of rxn':\n${out123}${err123}")
endif()

file(READ "${OUTPUT_DIR}/cases_1_2_3.net" net123)
if(NOT net123 MATCHES "1 0 1 f1")
    message(FATAL_ERROR "Case 1 missing reaction 1 with f1:\n${net123}")
endif()
if(NOT net123 MATCHES "2 0 1 f2")
    message(FATAL_ERROR "Case 1 missing reaction 2 with f2:\n${net123}")
endif()
if(NOT net123 MATCHES "f_zero\\(\\) max\\(0\\.0,\\(tfun\\('f1\\.tfun',time\\)-15\\)\\)")
    message(FATAL_ERROR "Case 2 corrupted 0.0 / tfun placement:\n${net123}")
endif()
if(NOT net123 MATCHES "f_ratio\\(\\) \\(tfun\\('B\\.tfun',time\\)\\+1\\)/\\(tfun\\('A\\.tfun',time\\)\\+1\\)")
    message(FATAL_ERROR "Case 3 swapped tfun calls:\n${net123}")
endif()
if(NOT net123 MATCHES "f_param\\(\\) tfun\\('f1\\.tfun',dose\\)")
    message(FATAL_ERROR "Valid parameter-indexed tfun missing:\n${net123}")
endif()

# --- Case 4a & 4b: tfun() in parameters block must be rejected ---
foreach(case_name IN ITEMS "case4a" "case4b")
    if(case_name STREQUAL "case4a")
        set(param_expr "tfun(\"f1.tfun\", time)")
    else()
        set(param_expr "1 + tfun(\"f1.tfun\", time)")
    endif()
    file(WRITE "${OUTPUT_DIR}/${case_name}.bngl" "begin model\nbegin parameters\n  kt ${param_expr}\nend parameters\nbegin molecule types\n  A()\nend molecule types\nbegin seed species\n  A() 0\nend seed species\nbegin reaction rules\n  0 -> A() kt\nend reaction rules\nend model\ngenerate_network({overwrite=>1})\n")
    execute_process(
        COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${OUTPUT_DIR}/${case_name}.bngl"
        WORKING_DIRECTORY "${OUTPUT_DIR}"
        RESULT_VARIABLE rc4
        OUTPUT_VARIABLE out4
        ERROR_VARIABLE err4
    )
    if(rc4 EQUAL 0)
        message(FATAL_ERROR "${case_name} should have failed for tfun() in parameters block:\n${out4}${err4}")
    endif()
    if(NOT "${out4}${err4}" MATCHES "parameters block")
        message(FATAL_ERROR "${case_name} did not report clear parameters-block error:\n${out4}${err4}")
    endif()
endforeach()

# --- Case 5a, 5b, 5c: expression index in tfun() must be rejected ---
foreach(idx_expr IN ITEMS "dose + 1" "dose+1" "time + 1")
    string(REGEX REPLACE "[^A-Za-z0-9]" "_" slug "${idx_expr}")
    file(WRITE "${OUTPUT_DIR}/case5_${slug}.bngl" "begin model\nbegin parameters\n  dose 0.3\nend parameters\nbegin molecule types\n  A()\nend molecule types\nbegin seed species\n  A() 0\nend seed species\nbegin functions\n  F() = tfun(\"f1.tfun\", ${idx_expr})\nend functions\nbegin reaction rules\n  0 -> A() F()\nend reaction rules\nend model\ngenerate_network({overwrite=>1})\n")
    execute_process(
        COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${OUTPUT_DIR}/case5_${slug}.bngl"
        WORKING_DIRECTORY "${OUTPUT_DIR}"
        RESULT_VARIABLE rc5
        OUTPUT_VARIABLE out5
        ERROR_VARIABLE err5
    )
    if(rc5 EQUAL 0)
        message(FATAL_ERROR "Case 5 (${idx_expr}) should have failed during generate_network:\n${out5}${err5}")
    endif()
    if(NOT "${out5}${err5}" MATCHES "single variable name")
        message(FATAL_ERROR "Case 5 (${idx_expr}) did not report clear index error:\n${out5}${err5}")
    endif()
endforeach()
