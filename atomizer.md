---
title: Atomizer
layout: default
permalink: /atomizer
parent: Tools
nav_order: 3
---

# Atomizer
Atomizer translates SBML models into BNGL. It can make a flat translation, in which each SBML species becomes a BNGL
species, or it can *atomize* the model: infer the molecules, binding sites and modification states that the SBML model
leaves implicit, and write its reactions as BNGL rules.

Atomizer is now part of [BioNetGen 3 (BNG3)](https://github.com/RuleWorld/BNG3), which is in alpha release
(see the [announcement](/#announcement-bionetgen-3-alpha-now-available)).

### Getting Started
Install BNG3 with the `full` extra, which adds python-libsbml and the other packages Atomizer needs:
```bash
python -m pip install --pre "bionetgen[full]>=3.0.0a1"
```

From the command line:
```bash
bionetgen atomize -i model.xml -o model.bngl -a
```
The `-a` flag turns on atomization; without it, Atomizer makes a flat translation. The
[command-line reference](https://github.com/RuleWorld/BNG3/blob/main/docs/cli_reference.md#bionetgen-atomize) lists the
other options.

From Python:
```python
import bionetgen

model = bionetgen.from_sbml("model.xml", atomize=True)   # a BioNetGen model, ready to simulate
bngl = bionetgen.sbml_to_bngl("model.xml", atomize=True)  # the translated model as BNGL text
```

When an SBML model uses a construct that Atomizer cannot represent, it stops with a diagnostic instead of translating
the model. These cases are listed in [SBML Atomizer limitations](https://github.com/RuleWorld/BNG3/blob/main/docs/ATOMIZER_LIMITATIONS.md).
Please report models that fail or translate incorrectly on the [BNG3 issues page](https://github.com/RuleWorld/BNG3/issues).

### Earlier Versions
PyBioNetGen (0.8.x) includes the previous version of Atomizer; see its
[documentation](https://pybionetgen.readthedocs.io/en/latest/atomizer.html). The original project page is
[here](https://ruleworld.github.io/atomizer/blog/basic/bng.html).

### Citing Atomizer
Tapia, J.-J., & Faeder, J. R. (2013). The Atomizer: extracting implicit molecular structure from reaction network models.
*Proceedings of ACM BCB '13*, 1–10. [doi:10.1145/2506583.2506688](https://doi.org/10.1145/2506583.2506688)

### Resources
 * [BNG3 command-line reference](https://github.com/RuleWorld/BNG3/blob/main/docs/cli_reference.md#bionetgen-atomize) - `bionetgen atomize`
 * [BNG3 Python API reference](https://github.com/RuleWorld/BNG3/blob/main/docs/api_reference.md) - `from_sbml` and `sbml_to_bngl`
 * [SBML Atomizer limitations](https://github.com/RuleWorld/BNG3/blob/main/docs/ATOMIZER_LIMITATIONS.md) - what Atomizer does not support
 * [PyBioNetGen documentation](https://pybionetgen.readthedocs.io/en/latest/atomizer.html) - Atomizer in PyBioNetGen 0.8.x
 * [COMBINE 2015 Presentation Slides](http://co.mbine.org/events/COMBINE_2015/agenda?q=system/files/combine2015-Tapia-Combine2015.pdf)
