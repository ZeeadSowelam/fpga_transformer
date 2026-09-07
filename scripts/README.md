# SystemVerilog wrapper generator

Context and maintenance notes for `sv_wrapper.py`.

## Purpose and usage

Keep this a small Python standard-library script. It exposes SystemVerilog logic
through a Verilog top-level module that Vivado's block-design **Add Module**
feature accepts. It adapts headers, not module implementations.

From the project root:

```bash
# Generate/register wrappers for all sources_1/new/*.sv files.
python3 scripts/sv_wrapper.py

# Generate/register only selected files.
python3 scripts/sv_wrapper.py fpga_transformer.srcs/sources_1/new/model_fetch.sv

# Choose a different project file (does not change the default source folder).
python3 scripts/sv_wrapper.py path/to/module.sv --project path/to/project.xpr
```

Outputs go beside the input: `<module>_wrapper.v`, and, when an enum input needs
casting, `<module>_bd_adapter.sv`. Parameters are forwarded and ports connect by
name. Source timescales are preserved. Generated files are overwritten on rerun;
handwritten files without the generator marker are protected.

The script directly adds generated files to the `.xpr` sources_1 fileset, with
Verilog/SystemVerilog file types and synthesis/implementation/simulation usage.
It does not launch Vivado, refresh its live session, or add original dependencies.
Keep original SV modules and packages registered as Design Sources. Reopen the
project to load external project-file changes; avoid saving a stale GUI project
over those changes. Select the `.v` wrapper with **Add Module**.

## Opt out

Put this line comment anywhere in a source file:

```systemverilog
// sv_wrapper: skip
```

The marker is case-sensitive, allows whitespace, and must occupy the whole line
comment (no trailing explanation). A string containing the marker does not count.
The check runs before parsing. Package-only files and files carrying the generated
file marker are also skipped automatically.

Skipping does not delete existing wrappers, adapters, or project entries. It does
not exclude the original SV file from Vivado. Internal child modules do not need
individual `.v` wrappers just because their parent is used in a block design.

## Supported subset and typedef approach

- One or more non-nested ANSI modules per file (one wrapper per module); scalar or one-dimensional packed input/output/inout
  ports using ordinary wire/logic/reg/bit types, with optional signedness.
- Integer/untyped parameters and simple shared ordinary port declarations.
- `import package_name::*;` using a sibling `package_name.sv` file. Simple
  `localparam int` package constants are substituted into header expressions;
  qualified references such as `types_pkg::TOKEN_W` are supported for imported
  packages. Repeated imports are allowed. Regenerate after changing constants.
- Explicitly sized `typedef enum logic [range] {...} name;` package types on
  individual input/output declarations. The `.v` boundary exposes a vector.
  Enum inputs use an SV adapter with an explicit `package::type'(signal)` cast;
  enum outputs connect to ordinary vectors without an input cast.
- `$clog2(...)` in width expressions, including nested calls. Its arguments still
  undergo unresolved-name checks: `$clog2(UNKNOWN)` must fail.

This is a narrow regex-based adapter, not a full SV parser or elaborator. Do not
assume arbitrary typedefs, package syntax, parameter expressions, macros,
interfaces, unpacked arrays, or shared enum declarations work. Packed-struct
flattening is not implemented. For structs, the recommended extension is an SV
adapter exposing either a packed vector or separate field ports to the `.v`
wrapper. Keep type conversions inside SV.

No AXI protocol logic or interface metadata is added. Check Vivado's inferred
interface grouping and clock/reset associations separately.

## Troubleshooting and validation history

Successful generation only proves the header was accepted. It does not validate
the module body, dependencies, synthesis, or block-design insertion.

Earlier versions of axi_read_itf/model_fetch and their generated wrappers passed
Vivado 2025.2 `xvlog` compilation and `xelab` elaboration using temporary files.
That check caught and led to fixing missing generated timescales. Later `$clog2`
checks covered parameters, nesting, package constants, and unknown arguments.
These checks are historical, not proof that the current evolving RTL passes.

During a subsequent read-only investigation, model_fetch_wrapper had 58 ports.
The concrete issue found was that model_fetch.sv instantiated
`trit_decode_stream` four times (decode0 through decode3), while trit_decode.sv
actually declared `module trit_decode`. No trit_decode_stream definition was found
in the project sources. This missing dependency was the likely reason the wrapper
could not be added to the BD; no fix was applied in that investigation. Recheck
current RTL before assuming the mismatch remains. The declared decoder ports
matched those instance connections.

AMD documents missing sources and syntax errors as reasons Add Module rejects a
module. Uncheck **Hide incompatible modules**, then hover over the wrapper to see
Vivado's reason. The consulted restrictions did not list a port-count limit;
there was no evidence that 58 ports caused the failure. The `.v` top-level can
contain ordinary SV children; those are not nested BD module references.

Sources consulted:

- [AMD UG994 2025.2: Referencing a Module](https://docs.amd.com/r/2025.2-English/ug994-vivado-ip-subsystems/Referencing-a-Module)
- [AMD UG994 2025.2: Module Reference Limitations](https://docs.amd.com/r/2025.2-English/ug994-vivado-ip-subsystems/Limitations-of-the-Module-Reference-Feature)

## Scope for future work

The user prefers straightforward execution and concise explanations. Generating
wrappers and registering them in the project was explicitly requested. Broader
Vivado infrastructure changes need permission; do not infer authorization for
unrelated project changes. Respect read-only requests.

This documentation task authorized edits only inside `scripts/`. Running the
normal generator would write outside that folder, so it was not run for this
task. For future scripts-only work, use temporary fixtures when allowed, and do
not run the generator against the real project merely to validate documentation.
