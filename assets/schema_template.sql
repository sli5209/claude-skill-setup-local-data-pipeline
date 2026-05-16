-- =====================================================================
-- 通用初始 schema(articles + article_comments + article_images)
-- =====================================================================
-- 來源:setup-local-data-pipeline skill 內附範本
-- 使用方式:
--   1. 複製成 supabase/migrations/<時間戳>_init_schema.sql
--   2. 視專案調整表名 / 欄位
--   3. supabase start 會自動套用
--
-- 設計原則:
--   * UUID PK,timestamptz 時間,Markdown 內文,HTML 備份
--   * AI 欄位(summary, embedding)先預留,Phase 4 才會寫入
--   * tags / tickers 陣列 + GIN 索引,@> 查詢快
--   * metadata JSONB 當逃生口,各來源特殊欄位丟這裡
--   * 個人單人用,RLS 關閉(雲端要對外時再開回)
-- =====================================================================

create extension if not exists "pg_trgm";
create extension if not exists "pgcrypto";
create extension if not exists "vector";


-- ---------------------------------------------------------------------
-- articles:主表
-- ---------------------------------------------------------------------
create table public.articles (
    id              uuid primary key default gen_random_uuid(),

    -- 來源辨識
    source_id       text not null,
    source_url      text not null unique,         -- 去重 key

    -- 基本資訊
    title           text not null,
    author          text,
    published_at    timestamptz,
    fetched_at      timestamptz not null default now(),
    updated_at      timestamptz not null default now(),

    -- 內容
    content_md      text not null,
    content_html    text,
    word_count      integer,

    -- AI 欄位(預留)
    summary         text,
    embedding       vector(1536),

    -- 分類
    tags            text[] not null default '{}',
    tickers         text[] not null default '{}',

    -- 狀態
    reading_status  text not null default 'unread'
                    check (reading_status in ('unread', 'reading', 'done', 'archived')),
    is_starred      boolean not null default false,

    -- 逃生口
    metadata        jsonb not null default '{}'::jsonb
);

comment on table public.articles is '主表,所有抓進來的文章';
comment on column public.articles.source_url is '原文 URL,UNIQUE 達成自動去重';
comment on column public.articles.content_md is 'Markdown 內文,渲染/AI/匯出都用這個';
comment on column public.articles.metadata is '各來源特殊欄位,例如 paywall 等級、付費類別';

-- 一般索引
create index articles_source_id_idx      on public.articles (source_id);
create index articles_published_at_idx   on public.articles (published_at desc);
create index articles_fetched_at_idx     on public.articles (fetched_at desc);
create index articles_reading_status_idx on public.articles (reading_status);
create index articles_is_starred_idx     on public.articles (is_starred) where is_starred = true;

-- 陣列 GIN
create index articles_tags_idx    on public.articles using gin (tags);
create index articles_tickers_idx on public.articles using gin (tickers);

-- 標題模糊比對
create index articles_title_trgm_idx on public.articles using gin (title gin_trgm_ops);

-- 全文搜尋(simple config 中文/英文通用)
create index articles_fts_idx on public.articles
    using gin (to_tsvector('simple',
        coalesce(title, '') || ' ' || coalesce(content_md, '')));


-- ---------------------------------------------------------------------
-- article_images:文章附圖
-- ---------------------------------------------------------------------
create table public.article_images (
    id          uuid primary key default gen_random_uuid(),
    article_id  uuid not null references public.articles(id) on delete cascade,

    image_url   text not null,
    local_path  text,                       -- 之後下載到 storage 後的本地路徑
    alt_text    text,
    position    integer not null default 0,

    created_at  timestamptz not null default now()
);
create index article_images_article_id_idx on public.article_images (article_id);


-- ---------------------------------------------------------------------
-- article_comments:留言區
-- ---------------------------------------------------------------------
create table public.article_comments (
    id                  uuid primary key default gen_random_uuid(),
    article_id          uuid not null references public.articles(id) on delete cascade,

    -- 來源
    source_id           text not null,
    source_comment_id   text not null,             -- 原平台 ID
    parent_comment_id   uuid references public.article_comments(id) on delete cascade,

    -- 留言者
    author_id           text,
    author_name         text,
    author_avatar_url   text,

    -- 內容
    content_md          text not null,
    content_html        text,

    -- 時間
    posted_at           timestamptz,
    fetched_at          timestamptz not null default now(),
    updated_at          timestamptz not null default now(),

    -- 其他
    like_count          integer not null default 0,
    is_pinned           boolean not null default false,
    is_deleted          boolean not null default false,
    metadata            jsonb not null default '{}'::jsonb,

    constraint article_comments_unique_source unique (source_id, source_comment_id)
);

create index article_comments_article_id_idx on public.article_comments (article_id);
create index article_comments_parent_idx     on public.article_comments (parent_comment_id);
create index article_comments_posted_at_idx  on public.article_comments (posted_at desc);
create index article_comments_author_id_idx  on public.article_comments (author_id);
create index article_comments_content_trgm_idx on public.article_comments using gin (content_md gin_trgm_ops);
create index article_comments_fts_idx on public.article_comments
    using gin (to_tsvector('simple', coalesce(content_md, '')));


-- ---------------------------------------------------------------------
-- updated_at 自動更新(共用 function + 多個 trigger)
-- ---------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger as $$
begin
    new.updated_at = now();
    return new;
end;
$$ language plpgsql;

create trigger articles_set_updated_at
    before update on public.articles
    for each row execute function public.set_updated_at();

create trigger article_comments_set_updated_at
    before update on public.article_comments
    for each row execute function public.set_updated_at();


-- ---------------------------------------------------------------------
-- 帶留言數的便捷 view
-- ---------------------------------------------------------------------
create or replace view public.articles_with_stats as
select
    a.*,
    coalesce(c.cnt, 0) as comment_count
from public.articles a
left join (
    select article_id, count(*) as cnt
    from public.article_comments
    where is_deleted = false
    group by article_id
) c on c.article_id = a.id;


-- ---------------------------------------------------------------------
-- RLS:個人用途關掉
-- ---------------------------------------------------------------------
alter table public.articles         disable row level security;
alter table public.article_images   disable row level security;
alter table public.article_comments disable row level security;
