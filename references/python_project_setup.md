# Python 專案搭建慣例

## 套件管理:uv,不要用 pip

**比喻**:pip 像走路,uv 像搭高鐵。同樣的事情快 10 倍以上。

裝法:
```powershell
powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
```

裝在 `$env:USERPROFILE\.local\bin\uv.exe`,要開新 PowerShell 視窗或 `$env:PATH` 加進去。

## 為什麼用 src/ layout

```
project/
├── pyproject.toml
├── src/
│   └── <package_name>/
│       ├── __init__.py
│       ├── config.py
│       ├── db.py
│       └── scrapers/
│           ├── __init__.py
│           └── ...
├── scripts/              ← 一次性 utility 腳本(login helper、explore)
├── tests/
└── .venv/                ← uv sync 自動建,別 commit
```

**好處**:
- import 時一律 `from <pkg> import ...`,不會跟 Python 內建模組名衝突
- 跑 pytest 時不會誤把專案根目錄當 module 搜
- 工程慣例,以後加 CI/CD 工具預設都吃 src/ layout

## pyproject.toml 基本骨架

從 `assets/pyproject.toml.template` 開始,主要區塊:

```toml
[project]
name = "<package_name>"
version = "0.1.0"
requires-python = ">=3.12"
dependencies = [
    "python-dotenv>=1.0",
    "pydantic-settings>=2.5",
    "sqlalchemy>=2.0",
    "psycopg[binary]>=3.2",
    "httpx>=0.28",
    "playwright>=1.49",
    "selectolax>=0.3",
    "markdownify>=0.13",
    "tenacity>=9.0",
    "typer>=0.13",
    "rich>=13.9",
]

[project.scripts]
<cmd_name> = "<package_name>.cli:app"   # 之後可以直接 quill ... 呼叫

[dependency-groups]
dev = ["pytest", "ruff", "mypy"]

[build-system]
requires = ["hatchling"]
build-backend = "hatchling.build"

[tool.hatch.build.targets.wheel]
packages = ["src/<package_name>"]
```

## 工作流程

```powershell
# 第一次 / 增加依賴後
uv sync

# 跑專案內定義的命令
uv run <cmd_name> ...

# 開 Python REPL 在 venv 內
uv run python

# 跑單一腳本
uv run python scripts/foo.py

# 加新依賴
uv add httpx tenacity
# 移除
uv remove httpx
```

## 集中讀環境變數(pydantic-settings)

`src/<pkg>/config.py`:

```python
from pathlib import Path
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )
    DATABASE_URL: str
    SUPABASE_URL: str
    SUPABASE_ANON_KEY: str
    # ... 其他

settings = Settings()  # type: ignore[call-arg]

# 專案根目錄(讓其他模組好定位資源檔)
PROJECT_ROOT = Path(__file__).resolve().parents[2]
AUTH_DIR = PROJECT_ROOT / ".auth"
AUTH_DIR.mkdir(exist_ok=True)
```

其他模組:
```python
from <pkg>.config import settings, AUTH_DIR
print(settings.DATABASE_URL)
```

## SQLAlchemy 連線常用 pattern

`src/<pkg>/db.py`:

```python
from contextlib import contextmanager
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker, Session
from <pkg>.config import settings


def _driver_url(url: str) -> str:
    """SQLAlchemy 需要 driver suffix."""
    if url.startswith("postgresql://"):
        return url.replace("postgresql://", "postgresql+psycopg://", 1)
    return url


_engine = None
_SessionLocal = None

def get_engine():
    global _engine
    if _engine is None:
        _engine = create_engine(_driver_url(settings.DATABASE_URL),
                                pool_pre_ping=True, future=True)
    return _engine

def get_sessionmaker():
    global _SessionLocal
    if _SessionLocal is None:
        _SessionLocal = sessionmaker(bind=get_engine(), expire_on_commit=False)
    return _SessionLocal


@contextmanager
def db_session():
    s = get_sessionmaker()()
    try:
        yield s
        s.commit()
    except Exception:
        s.rollback()
        raise
    finally:
        s.close()
```

使用:
```python
from <pkg>.db import db_session
from sqlalchemy import text

with db_session() as s:
    rows = s.execute(text("select * from articles limit 5")).all()
```

## 安裝 Playwright Chromium

```powershell
# --force 強制完整下載(避免之前中斷的殘檔誤導)
uv run playwright install chromium --force
```

下載約 180 MB,完成標誌:`Chrome for Testing <version> downloaded to ...`

驗證可啟動:
```powershell
uv run python -c "from playwright.sync_api import sync_playwright; p=sync_playwright().start(); b=p.chromium.launch(channel='msedge'); print('OK', b.version); b.close(); p.stop()"
```

**注意**:用 `channel="msedge"` 而非預設 Chromium(原因看 `windows_gotchas.md` 的 Smart App Control 段)。

## CLI 設計慣例(Typer)

```python
import typer
app = typer.Typer(no_args_is_help=True)

@app.command()
def scrape(months: int = 12, dry_run: bool = False):
    """抓近 N 個月文章."""
    ...

@app.command()
def stats():
    """看資料庫統計."""
    ...

if __name__ == "__main__":
    app()
```

`pyproject.toml` 的 `[project.scripts]` 把 `<cmd_name>` 指到 `<pkg>.cli:app`,之後就能 `uv run <cmd_name> scrape --months 6` 直接呼叫。

## 測試:把 .env 跟 .venv 都 gitignore

從 `assets/gitignore.template` 抄,已涵蓋:
- `.venv/`, `__pycache__/`, `*.pyc`
- `.env`(實際密碼),保留 `.env.example`(範本)
- `.auth/`(Playwright cookies)— **必須獨立行**,不能寫 inline 註解
