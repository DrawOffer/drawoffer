#!/usr/bin/env python3
"""从 upstream 后端源码生成 macOS 客户端的接口路由表，并核对客户端里写的接口路径。

    scripts/desktop-routes.py [--backend <目录>]           重新生成 DesktopRoutes.generated.swift，再核对
    scripts/desktop-routes.py --check [--backend <目录>]   只核对：路由表是否最新、客户端路径是否都存在且对桌面开放

后端用 `@client_access(desktop=True)` 标出桌面端能调的接口，这里把它们连同查询参数一起抄进客户端；
客户端只允许请求表里有的接口。后端删掉或收回某个接口时，核对会列出还在用它的文件与行号。
"""
import argparse, ast, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = ROOT / "apps/mac/Sources"
OUTPUT = SOURCES / "DrawOfferCore/API/DesktopRoutes.generated.swift"
VERBS = {"get", "post", "put", "patch", "delete", "websocket"}

# 没有 client_access 标记、但桌面端可以调的接口：不要求登录的公开接口，以及桌面登录本身。后端删掉它们时同样会报错。
PUBLIC = {
    "GET /api/agent/readiness", "GET /api/community-groups", "GET /api/company-logos/{token}", "GET /api/plugin-releases/current",
    "GET /api/auth/capabilities", "GET /api/auth/default-avatar", "GET /api/auth/desktop/capabilities", "GET /api/auth/desktop/me",
    "POST /api/auth/desktop/browser/exchange", "POST /api/auth/desktop/password", "POST /api/auth/desktop/refresh",
    "POST /api/auth/desktop/logout", "POST /api/auth/desktop/wechat/qrcode", "POST /api/auth/desktop/wechat/status",
    "POST /api/auth/desktop/wechat/exchange", "WEBSOCKET /api/mock-interviews/{uuid}/speech",
}

# 客户端已经写好、后端还没对桌面开放的接口：不进路由表（请求会在本机直接失败并走各处的退路），开放后从这里删掉再重新生成。
AWAITING_BACKEND = {
    "/api/resumes/{}/template-preview": "模板卡片悬停时用自己的内容预览",
    "/api/resumes/{}/experience/{}/doc": "练经历时读这段经历的复习稿",
}

NUMERIC = {"application_id", "asset_id", "company_id", "dataset_id", "folder_id", "import_id", "job_id", "key_id", "note_id",
           "question_id", "resume_id", "template_id"}


def placeholder(route: str, name: str) -> str:
    """路径参数的取值形状；后端多数写成 str，按参数名区分数字编号、UUID 等。认不出的按普通标识符处理。"""
    if name == "interview_id": return "{uuid}"
    if name == "upload_id": return "{hex}"
    if name in ("index", "sequence_no"): return "{index}"
    if name == "asset_name": return "{file}"
    if name in NUMERIC or (name == "session_id" and route.startswith("/interview-sessions")): return "{id}"
    return "{token}"


def called(node: ast.AST) -> str:
    return getattr(node.func, "id", getattr(node.func, "attr", "")) if isinstance(node, ast.Call) else ""


def query_keys(function, path: str, functions: dict, reads: bool) -> list[str]:
    """FastAPI 的规则：不在路径里、不是请求体或依赖的简单类型参数就是查询参数；`Depends(本文件函数)` 展开一层。
    没有默认值的参数分不出是请求体还是查询，只有读接口（没有请求体）才算查询。"""
    args = function.args
    names = args.args + args.kwonlyargs
    defaults = [None] * (len(args.args) - len(args.defaults)) + args.defaults + args.kw_defaults
    keys = []
    for arg, default in zip(names, defaults):
        kind = called(default)
        if kind == "Depends":
            target = getattr(default.args[0], "id", "") if default.args else ""
            if target in functions: keys += query_keys(functions[target], path, {}, False)
            continue
        if kind == "Query":
            alias = next((k.value.value for k in default.keywords if k.arg == "alias"), None)
            keys.append(alias or arg.arg)
            continue
        injected = arg.annotation and ast.unparse(arg.annotation) in ("Request", "Response", "BackgroundTasks")
        if kind or injected or "{" + arg.arg + "}" in path or (default is None and not reads): continue
        keys.append(arg.arg)
    return keys


def backend_routes(backend: pathlib.Path) -> dict[str, dict]:
    routes = {}
    for file in sorted((backend / "modules").rglob("*.py")) + sorted((backend / "api").rglob("*.py")):
        source = file.read_text()
        if "APIRouter" not in source or file.parent.name in ("open_api", "miniprogram") or "admin" in file.name: continue
        tree = ast.parse(source)
        prefixes = {}
        for node in tree.body:
            if isinstance(node, ast.Assign) and called(node.value) == "APIRouter":
                prefix = next((k.value.value for k in node.value.keywords if k.arg == "prefix"), "")
                prefixes.update({target.id: prefix for target in node.targets})
        # 对话附件的路由挂在 /agent 下面（agent/routes.py: router.include_router(attachment_router)）
        if file.name == "attachment_routes.py" and file.parent.name == "agent": prefixes = {name: "/agent" for name in prefixes}
        functions = {n.name: n for n in tree.body if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef))}
        for function in functions.values():
            desktop = any(called(d) == "client_access" and any(k.arg == "desktop" and getattr(k.value, "value", False) for k in d.keywords)
                          for d in function.decorator_list)
            for decorator in function.decorator_list:
                if not (isinstance(decorator, ast.Call) and isinstance(decorator.func, ast.Attribute) and decorator.func.attr in VERBS): continue
                if not (isinstance(decorator.func.value, ast.Name) and decorator.args and isinstance(decorator.args[0], ast.Constant)): continue
                path = prefixes.get(decorator.func.value.id, "") + decorator.args[0].value
                if ":path}" in path: continue  # 图片对象路径由 PaperAssets.path 单独核对
                template = "/api" + re.sub(r"\{(\w+)\}", lambda m: placeholder(path, m.group(1)), path)
                routes[f"{decorator.func.attr.upper()} {template}"] = {
                    "desktop": desktop, "query": sorted(set(query_keys(function, path, functions, decorator.func.attr == "get"))),
                    "where": f"{file.relative_to(backend)}:{function.lineno}"}
    return routes


def render(routes: dict[str, dict]) -> str:
    lines = [f"    {key}" + (" ? " + " ".join(value["query"]) if value["query"] else "")
             for key, value in sorted(routes.items(), key=lambda item: (item[0].split(" ")[1], item[0]))
             if value["desktop"] or key in PUBLIC]
    return ("// 由 scripts/desktop-routes.py 从 upstream 后端源码生成，不要手改。\n"
            "// 每行一个接口：方法、路径模板，问号后面是后端认识的查询参数。\n\n"
            "extension DesktopRoutes {\n    static let source = \"\"\"\n" + "\n".join(lines) + "\n    \"\"\"\n}\n")


def literals(sources: pathlib.Path):
    """源码里的 "/api/…" 字面量，把 `\\(…)` 插值换成 `{}`。"""
    for file in sorted(sources.rglob("*.swift")):
        if file == OUTPUT: continue
        for number, line in enumerate(file.read_text().split("\n"), 1):
            if line.lstrip().startswith("//"): continue
            for match in re.finditer(r'"(/api/)', line):
                text, i = "", match.start(1)
                while i < len(line) and line[i] != '"':
                    if line[i:i + 2] == "\\(":
                        depth, i = 1, i + 2
                        while depth and i < len(line):
                            depth += {"(": 1, ")": -1}.get(line[i], 0)
                            i += 1
                        text += "{}"
                    else:
                        text += line[i]
                        i += 1
                yield text, f"{file.relative_to(ROOT)}:{number}"


def check(routes: dict[str, dict]) -> int:
    problems = []
    for key in sorted(PUBLIC - routes.keys()): problems.append(f"后端已没有公开接口 {key}")
    if not OUTPUT.exists() or OUTPUT.read_text() != render(routes):
        problems.append(f"{OUTPUT.relative_to(ROOT)} 与后端不一致，运行 scripts/desktop-routes.py 重新生成")
    known = [(key.split(" ")[1], value["desktop"] or key in PUBLIC) for key, value in routes.items()]
    for text, where in literals(SOURCES):
        path = text.split("?")[0]
        # 以斜杠结尾的是前缀判断或拼接的前半段，按前缀核对
        if path in AWAITING_BACKEND or path.startswith("/api/assets"): continue
        # 双向通配：字面量里的插值可以是模板里的任何一段，模板里的占位符也可以是字面量里的任何写法
        pattern = "".join("[^/]+" if part == "{}" else re.escape(part) for part in re.split(r"(\{\})", path))
        pattern = re.compile("^" + pattern + ("" if path.endswith("/") else "$"))
        def fits(template: str) -> bool:
            if pattern.match(template): return True
            wild = "^" + re.sub(r"\\\{\w+\\\}", "[^/]+", re.escape(template)) + "$"
            return re.match(wild, path.replace("{}", "1")) is not None
        hits = [open_ for template, open_ in known if fits(template)]
        if not hits: problems.append(f"{where} 后端没有这个接口：{path}")
        elif not any(hits): problems.append(f"{where} 后端没有对桌面开放：{path}")
    for problem in problems: print("✘ " + problem)
    count = sum(value["desktop"] or key in PUBLIC for key, value in routes.items())
    print(f"路由表 {count} 个接口；" + (f"{len(problems)} 处不一致" if problems else "客户端路径全部对得上"))
    for path, purpose in AWAITING_BACKEND.items():
        if any(open_ and re.sub(r"\{\w+\}", "{}", template) == path for template, open_ in known):
            print(f"• {path} 已对桌面开放，可以从 AWAITING_BACKEND 里删掉（{purpose}）")
    return 1 if problems else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--backend", type=pathlib.Path, default=ROOT / "upstream/apps/backend/src/drawoffer")
    options = parser.parse_args()
    if not (options.backend / "modules").is_dir():
        print("找不到后端源码，先运行 git submodule update --init upstream", file=sys.stderr)
        return 2
    routes = backend_routes(options.backend)
    if not options.check:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(render(routes))
    return check(routes)


if __name__ == "__main__":
    sys.exit(main())
