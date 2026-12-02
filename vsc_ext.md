---
title: VS Code Extension
layout: default
permalink: /vsc_ext
parent: Tools
nav_order: 1
---

# BioNetGen VS Code Extension
This extension for VS Code provides features that make modeling in BioNetGen easier, such as syntax highlighting for BNGL and buttons for running and plotting models.

<img src="https://raw.githubusercontent.com/RuleWorld/BNG_vscode_extension/main/assets/featured.gif" alt="VS Code extension example"/>


### Installing the extension
The official extension, published by the BioNetGen developers, is **BioNetGen** (`BioNetGen-ext.biontegen-vscode-extension`). It is temporarily unavailable on the Visual Studio Marketplace. Until it returns, install it from GitHub:

1. Download the `.vsix` file for the latest release, currently [0.8.5](https://github.com/RuleWorld/BNG_vscode_extension/releases/tag/v0.8.5), from the [GitHub Releases page](https://github.com/RuleWorld/BNG_vscode_extension/releases).
2. In VS Code, open the Extensions view, click the `...` menu at the top, choose **Install from VSIX...**, and select the file. Or, from a terminal:
   ```bash
   code --install-extension biontegen-vscode-extension-0.8.5.vsix
   ```
3. Reload VS Code when prompted.

If you have the older **BioNetGen Language** extension (`als251.bngl`) installed, uninstall it first. It is no longer updated, and the two extensions conflict.

The editing features work right away. To run simulations and make plots, you also need Python 3, [PyBioNetGen](/pybng) and Perl; see the extension's [requirements](https://github.com/RuleWorld/BNG_vscode_extension#requirements). For a full setup that starts from installing VS Code, see the [installation instructions](/install).

If you have any issues using the extension, don't hesitate to post an [issue](https://github.com/RuleWorld/BNG_vscode_extension/issues) on GitHub!

<!-- TODO: Add ### News section back in when there's actually news to post -->
<!-- ### News -->

### Resources
 * [Documentation](https://bng-vscode-extension.readthedocs.io/en/latest/)
 * Tutorials using the extension are currently found [here](https://github.com/ZarifehHeidariRarani/BioNetGen-Tutorial)
 * [GitHub repo](https://github.com/RuleWorld/BNG_vscode_extension)
