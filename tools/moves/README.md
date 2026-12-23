# 原作招式库生成脚本

生成 `data/moves_canon.json`、`data/i18n/moves.json`，并回写 `data/roster_001_100.json` 的 learnset。来源与映射规则见 [docs/moves_sources.md](../../docs/moves_sources.md)。

PokéAPI 原始响应不入库，先缓存到仓库外的目录（如 `.asset-cache/pokeapi/`，已被 .gitignore 忽略时再放仓库内）：

```bash
C=/path/to/pokeapi_cache
mkdir -p $C/pokemon $C/move
bash tools/moves/fetch.sh pokemon $C/pokemon $(cat tools/moves/forms.txt)
python3 -I tools/moves/learnsets.py $C/pokemon tools/moves/forms.txt /tmp/learnsets_derived.json
bash tools/moves/fetch.sh move $C/move <招式 api id...>   # spec_moves.py 中列出的招式
python3 -I tools/moves/build_moves.py $C /tmp/learnsets_derived.json tools/moves .
```

`spec_moves.py`（招式的本作数值与状态映射）和 `spec_families.py`（每条进化线逐阶段配招）是手工维护的规格；改动后重跑 `build_moves.py`，再跑 `tests/creatures/test_moves_canon.gd` 与 `tests/creatures/test_roster_100.gd`。
