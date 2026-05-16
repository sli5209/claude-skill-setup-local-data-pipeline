# Supabase 本地設置慣例

## 核心概念

**Supabase 是什麼**:把 PostgreSQL + 自動生成 REST API + 後台管理介面(Studio)打包成「一鍵跑起來的箱子」的開源平台。

**為什麼用 Supabase 而非單純 Postgres**:
1. **內建 Studio**(http://127.0.0.1:54323):像 phpMyAdmin 但漂亮,免費當資料庫後台 UI
2. **自動 REST API**(/api/contents 之類):之後做 Next.js 前端不用自己寫 backend
3. **本地跑 = 雲端跑**:`supabase start` 跑的 Docker images 跟雲端 Supabase 一模一樣,搬家成本接近 0

## 標準目錄結構

```
project/
└── supabase/
    ├── config.toml              ← supabase init 產生,各服務 port/開關
    ├── .gitignore               ← supabase 自帶
    ├── migrations/
    │   ├── 20260101120000_init_schema.sql
    │   ├── 20260102093045_add_comments.sql
    │   └── ...
    └── seed.sql                 ← 啟動時自動套用的測試資料(可選)
```

## Migration 命名規則

格式:`YYYYMMDDHHMMSS_<name>.sql`(UTC 時間戳)

用 `supabase migration new <name>` 自動產生正確檔名:
```powershell
supabase migration new add_users
# 產生 supabase/migrations/<時間戳>_add_users.sql
```

## 常用 SQL 慣例

從 `assets/schema_template.sql` 開始,內含:

### 必開的擴充功能

```sql
create extension if not exists "pg_trgm";    -- 模糊比對(用在標題搜尋)
create extension if not exists "pgcrypto";   -- gen_random_uuid()
create extension if not exists "vector";     -- 向量(AI 語意搜尋預留)
```

### PK 與時間欄位

```sql
id              uuid primary key default gen_random_uuid(),  -- 不要用 serial / int
created_at      timestamptz not null default now(),          -- 一律 timestamptz
updated_at      timestamptz not null default now(),
```

### updated_at 自動更新 trigger

```sql
create or replace function public.set_updated_at()
returns trigger as $$
begin new.updated_at = now(); return new; end;
$$ language plpgsql;

create trigger <表名>_set_updated_at
    before update on public.<表名>
    for each row execute function public.set_updated_at();
```

### 全文搜尋索引(中文也能用)

```sql
-- 不分詞的 'simple' config 對中文 / 英文都能用
create index <表名>_fts_idx on public.<表名>
    using gin (to_tsvector('simple',
        coalesce(title, '') || ' ' || coalesce(content_md, '')));
```

> 進階:中文要更精準分詞可用 `zhparser` 擴充,但 Supabase 預設映像沒裝,搬上雲端要客製 Docker。`simple` 對個人用途夠用。

### 陣列欄位 + GIN 索引

```sql
tags     text[] not null default '{}',
tickers  text[] not null default '{}',

create index <表名>_tags_idx    on public.<表名> using gin (tags);
create index <表名>_tickers_idx on public.<表名> using gin (tickers);
```

查詢:`where '某 tag' = any(tags)` 或 `where tags @> array['標籤 A']`

### Row Level Security(個人用途關掉)

```sql
-- 個人單人用,不需要使用者驗證/權限
alter table public.<表名> disable row level security;
```

> Supabase 預設 RLS 開啟,沒有 policy 等於 lock 死。**個人用途一律關掉**,之後雲端開放給其他使用者再開回。

## 啟動 / 停止 / 重設

```powershell
supabase start          # 啟動全套(Postgres + Studio + REST + ...)
supabase stop           # 停掉(下次再 start 資料保留)
supabase status         # 看 URL / Keys
supabase db reset       # 砍掉資料重來,跑所有 migration + seed
```

## 從 Python 連 Supabase 本地

兩條路:

### 路徑 A:SQLAlchemy 直連 Postgres(這 skill 預設)

連線字串(supabase start 印出來的):
```
DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:54322/postgres
```

注意 SQLAlchemy 要用 driver-suffixed URL:
```python
url.replace("postgresql://", "postgresql+psycopg://", 1)
```

### 路徑 B:走 Supabase Python client(REST API)

```python
from supabase import create_client
client = create_client(SUPABASE_URL, SUPABASE_ANON_KEY)
client.table("articles").select("*").execute()
```

**何時用哪個**:
- 寫入大量資料(scraper) → 用 A,直接寫 SQL,UPSERT 速度快
- 前端 / 簡單 CRUD → 用 B,跟之後 Next.js 統一

## UPSERT(去重 + 增量更新)模式

```python
from sqlalchemy import text

stmt = text("""
    insert into public.articles
        (source_url, title, content_md, ..., metadata)
    values
        (:source_url, :title, :content_md, ..., cast(:metadata as jsonb))
    on conflict (source_url) do update set
        title        = excluded.title,
        content_md   = excluded.content_md,
        ...
        fetched_at   = now()
    returning id
""")
```

關鍵點:
1. **`source_url UNIQUE`** 是去重 key,不是 `id`(id 是內部隨機 UUID)
2. **`cast(:metadata as jsonb)`** 不能寫 `:metadata::jsonb`(SQLAlchemy 雷,見 windows_gotchas.md)
3. **`excluded.<col>`** 是 PostgreSQL UPSERT 專用,代表「想插入但衝突的那個值」
4. **`returning id`** 給你拿到剛 upsert 的 row id,後續 FK 用

## 開啟 Studio 後台 UI

```
http://127.0.0.1:54323
```

主要逛這幾個地方:
- **Table Editor**:像 Airtable 一樣看/改資料
- **SQL Editor**:寫 SQL 即時跑,結果表格顯示
- **Database → Tables**:看 schema、索引、外鍵
- **Database → Extensions**:看擴充功能狀態
- **API Docs**:自動生成的 REST API 文件

## 關閉前的禮儀

不一定要 `supabase stop` 才能關電腦,但建議:
- Docker 容器在背景每分鐘吃 1-2 GB RAM
- 短時間不用就 `supabase stop` 省電
- 開回來 30 秒就好(不像 first run 要 5-10 min)
