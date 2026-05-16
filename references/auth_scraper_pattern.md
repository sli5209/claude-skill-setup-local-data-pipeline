# 認證型爬蟲(登入網站)模式

## 為什麼不能用「密碼直接自動登入」

**業界經驗**:Google / Cloudflare / Akamai 投入巨額資源偵測自動化瀏覽器。Playwright 預設帶這些特徵,被擋幾乎是必然:

- `navigator.webdriver = true`
- `--enable-automation` 命令列旗標
- 缺少真實使用者的瀏覽器歷史
- 某些 JS API 行為跟 headless 不同

**後果**:
- Google OAuth popup 顯示空白(about:blank)
- Cloudflare 跳 challenge 頁無限循環
- 帳號異常鎖定 → 要去身分驗證
- 嚴重情況直接停用帳號

**正解**:**讓使用者用真實瀏覽器登入一次**,把瀏覽器的「登入狀態」(cookies + localStorage)**匯出存檔**,之後爬蟲帶這個檔案就跟「已登入使用者」一樣。

## 三層防偵測

從淺到深,要全部套上才能應付各種情境:

### 1. `channel="msedge"`(避開 Smart App Control)

Win11 新筆電 Smart App Control 處於 Eval 模式時,會擋未簽章的執行檔。Playwright 自帶的 Chromium(Chrome for Testing)**沒有 Authenticode 簽章**,直接被擋。

```python
browser = p.chromium.launch(channel="msedge", ...)
# 改走系統 Edge,Microsoft 自家簽章,通過
```

### 2. `launch_persistent_context` + `user_data_dir`

預設的 `launch()` 每次都建乾淨的「無痕模式」session,Google 一秒看穿。改用 persistent context,讓 Playwright 用一個**持久化 profile 資料夾**,模擬真實使用者的瀏覽器。

```python
from pathlib import Path
AUTH_DIR = Path(".auth")
AUTH_DIR.mkdir(exist_ok=True)

context = p.chromium.launch_persistent_context(
    user_data_dir=str(AUTH_DIR / "edge-profile-<site>"),
    channel="msedge",
    headless=False,
    viewport=None,  # 用瀏覽器原生大小
    locale="zh-TW",
    ...
)
# 注意:用 persistent_context 後,不能再用 storage_state 參數
# Cookie 用 context.add_cookies(...) 載入,context.cookies() 取出
```

### 3. `ignore_default_args=["--enable-automation"]`

Playwright 預設帶這個 flag,讓 `navigator.webdriver = true`。明確移除:

```python
context = p.chromium.launch_persistent_context(
    ...,
    args=["--disable-blink-features=AutomationControlled"],
    ignore_default_args=["--enable-automation"],
)
```

> 三層全部套上,Google OAuth、Substack、Vocus 等預設站都能正常登入。

## 登入流程(login_helper.py)

從 `assets/login_helper.py.template` 改 placeholder。流程:

1. 程式打開 Edge 視窗,自動導到目標網站登入頁
2. **使用者親自操作**:正常用 Google / Email / 任何方式登入
3. 使用者驗證「能看到付費內容」,**回 terminal 按 Enter**
4. 程式呼叫 `context.storage_state(path=".auth/<site>.json")` 把 cookies + localStorage 全部存起來
5. 印出 cookie 數量、關鍵 cookie 名稱(不印 value,避免外洩)

**儲存檔長這樣**:
```json
{
  "cookies": [
    {"name": "id_token", "value": "...", "domain": "site.com", "expires": ...},
    ...
  ],
  "origins": [
    {"origin": "https://site.com", "localStorage": [...]}
  ]
}
```

存在 `.auth/<site>.json` 必須 gitignore(這個檔有等同密碼的權限)。

## API 探勘(explore_api.py)

從 `assets/explore_api.py.template` 開始。

**為什麼要探勘**:現代網站(2020 後)幾乎全部是「前端 JS 呼叫後端 API 拿 JSON」,不是直接渲染 HTML。**爬蟲不要去 parse HTML**,直接呼叫 API 拿 JSON 才精準、快、穩。

探勘流程:

1. 用 `launch_persistent_context` 開瀏覽器(套用 storage_state)
2. 走訪目標頁面(列表、單篇、留言區)
3. **`page.on("response", ...)`** 監聽所有網路請求
4. 過濾掉靜態資源(`.js`, `.css`, 圖片,Google Analytics 等),只留下 API
5. 把 request URL + headers + response body 存到 `.auth/<site>_api_samples/<idx>_<endpoint>.json`

跑完看那些 samples,你會發現:
- **列表 API**:有分頁參數(`page=1&num=10`)
- **單篇 API**:用 ID 查詢
- **留言 API**:可能跟單篇分離
- **驗證 header**:通常是 `Authorization: Bearer <JWT>`,JWT 從 cookie 的 `id_token` 之類的拿

## 寫正式 Scraper

有了 API 樣本後,寫真正的 scraper。不用再開瀏覽器,純 httpx 呼叫就好(快 10 倍)。

```python
import httpx, json
from pathlib import Path

# 載入 cookie 取 token
state = json.loads(Path(".auth/<site>.json").read_text(encoding="utf-8"))
id_token = next(c["value"] for c in state["cookies"]
                if c["name"] == "id_token" and "<site>" in c["domain"])
cookies = {c["name"]: c["value"] for c in state["cookies"] if "<site>" in c["domain"]}

client = httpx.Client(
    base_url="https://api.<site>.com",
    headers={
        "Authorization": f"Bearer {id_token}",
        "User-Agent": "Mozilla/5.0 ... Edg/148.0",
        "Accept": "application/json, text/plain, */*",
        "Referer": "https://<site>.com/",
    },
    cookies=cookies,
    timeout=30.0,
)

# 翻頁列表
page = 1
while True:
    r = client.get("/api/contents", params={"page": page, "num": 10})
    if r.status_code == 401:
        raise RuntimeError("Token expired, re-run login_helper.py")
    items = r.json().get("contents", [])
    if not items: break
    for item in items:
        process(item)
    page += 1
    time.sleep(0.6)  # 不要打太兇
```

## 雷區清單

實戰踩過的:

### 1. `item._id` 不是文章 ID

某些網站(如 Vocus)的列表 API 回傳結構:
```json
{
  "_id": "<content_id>",          ← 列表項 ID(content 層級)
  "article": {
    "_id": "<article_id>",        ← 真正的 article ID
    "title": "...", ...
  },
  "contentId": "<article_id>"     ← 也是 article ID
}
```

要查 `/api/article/<id>` 必須用 `item.article._id` 或 `item.contentId`,**不是** `item._id`。否則 400 Bad Request。

### 2. 嵌套留言的 reply 物件結構不同

頂層留言含完整 `user` 物件,但回覆(`msgs` 陣列裡的 item)可能只有 `userId`。scraper 要 fallback:
```python
user = comment.get("user") or {}
if isinstance(user, list): user = user[0] if user else {}
author_id = user.get("_id") or comment.get("userId")
author_name = user.get("fullname")  # 對 reply 可能是 None
```

### 3. tags 欄位可能是 list[dict] 不是 list[str]

```python
# 防禦寫法
def flatten_tags(raw):
    if not raw: return []
    out = []
    for t in raw:
        if isinstance(t, str): out.append(t)
        elif isinstance(t, dict):
            title = t.get("title") or t.get("name")
            if title: out.append(str(title))
    return out
```

塞進 Postgres `text[]` 之前一定先壓平。

### 4. 速率限制與 retry

用 `tenacity`:
```python
from tenacity import retry, retry_if_exception_type, stop_after_attempt, wait_exponential
import httpx

@retry(
    retry=retry_if_exception_type(httpx.HTTPError),
    stop=stop_after_attempt(3),
    wait=wait_exponential(multiplier=1, min=1, max=8),
    reraise=True,
)
def safe_get(client, path, params=None):
    r = client.get(path, params=params)
    r.raise_for_status()
    return r.json()
```

每次請求之間 sleep 0.5-1 秒。

## Cookie 過期處理

JWT id_token 通常 7-30 天過期。處理方式:
1. scraper 捕捉 `401 Unauthorized` 並丟人類可讀錯誤
2. 訊息:「id_token 已過期,請重跑 `uv run python scripts/login_<site>.py`」
3. 使用者重登一次就好,**不要嘗試自動 refresh**(refresh flow 容易被偵測)

## 法律與倫理

- **公開內容**:多數網站 ToS 容許「合理使用」(自己看、不再散布)
- **付費訂閱內容**:你已付費 = 有權看,自動化下載通常算灰色地帶
- **個人自用、不公開散布**:風險最低
- **絕對不要**:把抓下來的內容公開貼到網路、做免費鏡像站、二次商業利用

把這條跟使用者講清楚,讓他們自己負責。skill 提供工具,使用方式是使用者責任。
