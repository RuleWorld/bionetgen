# Regression test for issue #277:
# 1. Sat, MM, and Hill rate laws all export to SBML without errors.
# 2. Positional reactant ordering is preserved even when the substrate species
#    index (S2 = Sub) is larger than the enzyme species index (S1 = Enz).
# 3. Exported MathML matches Network3 semantics for Sat, MM, and Hill.

file(MAKE_DIRECTORY "${OUTPUT_DIR}")

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "${BNG2_PATH}" --outdir "${OUTPUT_DIR}" "${MODEL_PATH}"
    WORKING_DIRECTORY "${OUTPUT_DIR}"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

if(NOT result EQUAL 0)
    message(FATAL_ERROR "BNG2 failed on issue #277 fixture with ${result}:\n${output}${error}")
endif()

set(sbml_path "${OUTPUT_DIR}/issue_277_sbml_sat_mm_hill_sbml.xml")
if(NOT EXISTS "${sbml_path}")
    message(FATAL_ERROR "Expected SBML output was not created: ${sbml_path}")
endif()

file(READ "${sbml_path}" sbml)

# Extract R1 (Sat), R2 (MM), and R3 (Hill) reaction blocks
string(REGEX MATCH "<reaction id=\"R1\"[^>]*>.*</reaction>[ \t\r\n]*<reaction id=\"R2\"" r1_match "${sbml}")
string(REGEX REPLACE "<reaction id=\"R2\"$" "" r1_block "${r1_match}")
if(r1_block STREQUAL "")
    message(FATAL_ERROR "Could not locate R1 (Sat) in SBML:\n${sbml}")
endif()

string(REGEX MATCH "<reaction id=\"R2\"[^>]*>.*</reaction>[ \t\r\n]*<reaction id=\"R3\"" r2_match "${sbml}")
string(REGEX REPLACE "<reaction id=\"R3\"$" "" r2_block "${r2_match}")
if(r2_block STREQUAL "")
    message(FATAL_ERROR "Could not locate R2 (MM) in SBML:\n${sbml}")
endif()

string(REGEX MATCH "<reaction id=\"R3\"[^>]*>.*</reaction>" r3_block "${sbml}")
if(r3_block STREQUAL "")
    message(FATAL_ERROR "Could not locate R3 (Hill) in SBML:\n${sbml}")
endif()

# Verify R1 (Sat): denominator must saturate on S2 (Sub), NOT S1 (Enz),
# and numerator includes both S2 and S1 matching Network3.
string(REGEX MATCH "<plus/>[ \t\r\n]*<ci> K_sat </ci>[ \t\r\n]*<ci> S2 </ci>" sat_denom "${r1_block}")
if(sat_denom STREQUAL "")
    message(FATAL_ERROR "R1 (Sat) denominator did not bind substrate S2:\n${r1_block}")
endif()
string(REGEX MATCH "<times/>[ \t\r\n]*<ci> k_sat </ci>[ \t\r\n]*<ci> S2 </ci>[ \t\r\n]*<ci> S1 </ci>" sat_num "${r1_block}")
if(sat_num STREQUAL "")
    message(FATAL_ERROR "R1 (Sat) numerator did not match Network3 formula k_sat*S2*S1:\n${r1_block}")
endif()

# Verify R2 (MM): total-QSSA cancellation-free formula with St=S2, Et=S1
string(REGEX MATCH "<times/>[ \t\r\n]*<cn> 2 </cn>[ \t\r\n]*<ci> kcat </ci>[ \t\r\n]*<ci> S2 </ci>[ \t\r\n]*<ci> S1 </ci>" mm_num "${r2_block}")
if(mm_num STREQUAL "")
    message(FATAL_ERROR "R2 (MM) numerator missing 2*kcat*S2*S1:\n${r2_block}")
endif()
string(REGEX MATCH "<minus/>[ \t\r\n]*<ci> S2 </ci>[ \t\r\n]*<apply>[ \t\r\n]*<plus/>[ \t\r\n]*<ci> Km </ci>[ \t\r\n]*<ci> S1 </ci>" mm_b "${r2_block}")
if(mm_b STREQUAL "")
    message(FATAL_ERROR "R2 (MM) discriminant missing St - (Km + Et) with St=S2, Et=S1:\n${r2_block}")
endif()
string(REGEX MATCH "<times/>[ \t\r\n]*<cn> 4 </cn>[ \t\r\n]*<ci> S2 </ci>[ \t\r\n]*<ci> Km </ci>" mm_4sk "${r2_block}")
if(mm_4sk STREQUAL "")
    message(FATAL_ERROR "R2 (MM) discriminant missing 4*S2*Km:\n${r2_block}")
endif()

# Verify R3 (Hill): Vmax * S2^nh * S1 / (Kh^nh + S2^nh)
string(REGEX MATCH "<times/>[ \t\r\n]*<ci> Vmax </ci>[ \t\r\n]*<apply>[ \t\r\n]*<power/>[ \t\r\n]*<ci> S2 </ci>[ \t\r\n]*<ci> nh </ci>[ \t\r\n]*</apply>[ \t\r\n]*<ci> S1 </ci>" hill_num "${r3_block}")
if(hill_num STREQUAL "")
    message(FATAL_ERROR "R3 (Hill) numerator missing Vmax * S2^nh * S1:\n${r3_block}")
endif()
string(REGEX MATCH "<plus/>[ \t\r\n]*<apply>[ \t\r\n]*<power/>[ \t\r\n]*<ci> Kh </ci>[ \t\r\n]*<ci> nh </ci>[ \t\r\n]*</apply>[ \t\r\n]*<apply>[ \t\r\n]*<power/>[ \t\r\n]*<ci> S2 </ci>[ \t\r\n]*<ci> nh </ci>" hill_denom "${r3_block}")
if(hill_denom STREQUAL "")
    message(FATAL_ERROR "R3 (Hill) denominator missing Kh^nh + S2^nh:\n${r3_block}")
endif()
