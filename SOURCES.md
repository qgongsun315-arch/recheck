# Source and license inventory · 来源与许可

Recheck uses the [Apache-2.0 license](LICENSE). The analysis in MoonBit, Node adapters and fixture collectors are part of this project. The repository history includes earlier local prototypes. AI tools assisted with implementation, tests and documentation.

## Distributed files

| Artifact | Contents | Notices |
| --- | --- | --- |
| GitHub source and Mooncakes module | MoonBit library, tests, example, adapters, verification tools and documented fixtures | Recheck LICENSE. The registry archive excludes hidden development files, including CI configuration. |
| Standalone Node ZIP | Recheck code, compiled MoonBit standard library code, guide and synthetic examples | LICENSE, CORE-LICENSE and CORE-NOTICE copied from the build inputs by [build-cli.py](build-cli.py) |
| Browser check | A compiled subset of the same release and synthetic examples with a local user interface | LICENSE.txt, CORE-LICENSE.txt and CORE-NOTICE.txt beside the page |

The source checkout uses [moonbitlang/core](https://github.com/moonbitlang/core). CI pins the matching compiler and core archives in the installation script under `.github/scripts`. Recheck keeps the full standard library notices in binary distributions.

## Inputs used for optional experiments

| Input | License | Provenance |
| --- | --- | --- |
| [PyPA packaging 26.3](https://pypi.org/project/packaging/26.3/) | Apache-2.0 OR BSD-2-Clause | [Timestamp and checked-hash control](integration/packaging/README.md) |
| [Apache Commons Lang](https://commons.apache.org/proper/commons-lang/) 3.5 and 3.17.0 | Apache-2.0 | [Pinned Apache sources, Maven Central archives, constant and lookup controls](integration/commons_lang/README.md) |
| [doit 0.37.0](https://pypi.org/project/doit/0.37.0/) | MIT | [Declared dependencies and forced execution](integration/doit/README.md) |
| [TypeScript 5.9.3](https://github.com/microsoft/TypeScript/blob/v5.9.3/LICENSE.txt) | Apache-2.0 | [Re-export experiment](integration/typescript/README.md) with an original fixture inspired by [issue 65962](https://github.com/microsoft/TypeScript/issues/65962) |

Experiment scripts verify pinned digests before use. They operate on temporary copies. The packages, compiler archives, upstream repository trees and compiled third-party applications are excluded from the release. See the [fixture index](examples/README.md) for the distinction between recorded and synthetic data. No upstream endorsement or external adoption is implied.
