import { useMemo, useState } from "react";

const MAX_BLOCKS = 350;

function countDirectives(text) {
  return text.split("\n").reduce((acc, line) => {
    const s = line.trim();
    if (!s || s.startsWith("#")) {
      return acc;
    }
    return s.endsWith(";") ? acc + 1 : acc;
  }, 0);
}

function parseBlocks(text) {
  const lines = text.split("\n");
  const stack = [];
  const blocks = [];

  for (let i = 0; i < lines.length; i += 1) {
    const lineNo = i + 1;
    const raw = lines[i];
    const noComment = raw.split("#", 1)[0];
    const openCount = (noComment.match(/\{/g) || []).length;
    const closeCount = (noComment.match(/\}/g) || []).length;

    if (openCount > 0) {
      const header = noComment.split("{", 1)[0].trim();
      let type = "block";
      let title = "block";

      if (header) {
        type = header.split(/\s+/)[0];
        title = header;
      }

      for (let n = 0; n < openCount; n += 1) {
        stack.push({
          type,
          title,
          startLine: lineNo
        });
      }
    }

    for (let n = 0; n < closeCount; n += 1) {
      const top = stack.pop();
      if (!top) {
        continue;
      }
      if (!["server", "location", "upstream"].includes(top.type)) {
        continue;
      }
      const snippet = lines.slice(top.startLine - 1, lineNo).join("\n").trim();
      blocks.push({
        ...top,
        endLine: lineNo,
        snippet
      });
    }
  }

  return blocks.sort((a, b) => a.startLine - b.startLine);
}

function App() {
  const [filename, setFilename] = useState("");
  const [content, setContent] = useState("");
  const [query, setQuery] = useState("");
  const [blockType, setBlockType] = useState("all");
  const [error, setError] = useState("");

  const parsedBlocks = useMemo(() => {
    if (!content) {
      return [];
    }
    return parseBlocks(content);
  }, [content]);

  const filteredBlocks = useMemo(() => {
    const q = query.trim().toLowerCase();
    return parsedBlocks
      .filter((b) => blockType === "all" || b.type === blockType)
      .filter((b) => {
        if (!q) {
          return true;
        }
        return (
          b.title.toLowerCase().includes(q) || b.snippet.toLowerCase().includes(q)
        );
      })
      .slice(0, MAX_BLOCKS);
  }, [parsedBlocks, query, blockType]);

  const stats = useMemo(() => {
    if (!content) {
      return null;
    }
    const serverCount = parsedBlocks.filter((b) => b.type === "server").length;
    const locationCount = parsedBlocks.filter((b) => b.type === "location").length;
    const upstreamCount = parsedBlocks.filter((b) => b.type === "upstream").length;
    return {
      directives: countDirectives(content),
      totalBlocks: parsedBlocks.length,
      matchedBlocks: filteredBlocks.length,
      serverCount,
      locationCount,
      upstreamCount
    };
  }, [content, parsedBlocks, filteredBlocks.length]);

  async function onFileChange(event) {
    const file = event.target.files?.[0];
    if (!file) {
      return;
    }
    if (!/\.(conf|txt)$/i.test(file.name)) {
      setError("Please upload a .conf or .txt file.");
      return;
    }

    try {
      const text = await file.text();
      if (!text.trim()) {
        setError("File is empty.");
        return;
      }
      setError("");
      setFilename(file.name);
      setContent(text);
    } catch {
      setError("Failed to read file.");
    }
  }

  return (
    <div className="page">
      <div className="backdrop one" />
      <div className="backdrop two" />
      <main className="container">
        <h1>Nginx Config Explorer</h1>
        <p className="subtitle">
          Upload config dump, search instantly, and inspect server, location, and upstream blocks.
        </p>

        <section className="panel">
          {error ? <div className="error">{error}</div> : null}
          <div className="controls">
            <label className="control">
              <span>Config file</span>
              <input type="file" accept=".conf,.txt,text/plain" onChange={onFileChange} />
            </label>

            <label className="control">
              <span>Keyword</span>
              <input
                type="text"
                placeholder="server_name, proxy_pass, /api, domain..."
                value={query}
                onChange={(e) => setQuery(e.target.value)}
              />
            </label>

            <label className="control">
              <span>Block type</span>
              <select value={blockType} onChange={(e) => setBlockType(e.target.value)}>
                <option value="all">All</option>
                <option value="server">server</option>
                <option value="location">location</option>
                <option value="upstream">upstream</option>
              </select>
            </label>
          </div>
        </section>

        {stats ? (
          <section className="stats">
            <span>{filename}</span>
            <span>Total blocks: {stats.totalBlocks}</span>
            <span>Matched: {stats.matchedBlocks}</span>
            <span>Directives: {stats.directives}</span>
            <span>server: {stats.serverCount}</span>
            <span>location: {stats.locationCount}</span>
            <span>upstream: {stats.upstreamCount}</span>
          </section>
        ) : null}

        {filteredBlocks.length > 0 ? (
          <section className="results">
            {filteredBlocks.map((block, idx) => (
              <article className="block" key={`${block.startLine}-${idx}`}>
                <header>
                  <strong>{block.type}</strong>
                  <span>
                    lines {block.startLine}-{block.endLine}
                  </span>
                  <span className="title">{block.title}</span>
                </header>
                <pre>{block.snippet}</pre>
              </article>
            ))}
          </section>
        ) : null}
      </main>
    </div>
  );
}

export default App;
