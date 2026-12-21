// Renders a small, safe subset of markdown: headings, lists, code, bold.
//
// The model's answer is untrusted. It is only ever added as text, never as HTML,
// so tags, images and links in an answer show up as plain text and load nothing.

const LIST_ITEM = /^(\s*)([-*]|\d+[.)])\s+(.*)$/;
const FENCE = /^(\s*)```/;
const HEADING = /^#{1,6}\s+(.*)$/;

function element(tag, text) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  return node;
}

function addInline(parent, text) {
  for (const part of text.split(/(`[^`]+`|\*\*.+?\*\*)/)) {
    if (/^`[^`]+`$/.test(part)) {
      parent.append(element("code", part.slice(1, -1)));
    } else if (/^\*\*.+\*\*$/.test(part)) {
      const strong = element("strong");
      addInline(strong, part.slice(2, -2));
      parent.append(strong);
    } else if (part) {
      parent.append(part);
    }
  }
}

export function renderMarkdown(text) {
  const root = document.createDocumentFragment();
  const lines = text.replaceAll("\r", "").split("\n");
  let lists = []; // open lists, outermost first: { indent, node }
  let paragraph = null;

  // Indented blocks belong to the list item above them.
  const container = (indent) => {
    while (lists.length && indent <= lists.at(-1).indent) lists.pop();
    return lists.length ? lists.at(-1).node.lastElementChild : root;
  };

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const indent = line.search(/\S/);
    if (indent < 0) {
      paragraph = null;
      continue;
    }

    if (FENCE.test(line)) {
      const code = [];
      while (++i < lines.length && !FENCE.test(lines[i])) {
        code.push(lines[i].slice(Math.min(indent, Math.max(lines[i].search(/\S/), 0))));
      }
      const pre = element("pre");
      pre.append(element("code", code.join("\n")));
      container(indent).append(pre);
      paragraph = null;
      continue;
    }

    const item = line.match(LIST_ITEM);
    if (item) {
      const tag = /\d/.test(item[2]) ? "ol" : "ul";
      while (lists.length && indent < lists.at(-1).indent) lists.pop();
      let list = lists.at(-1);
      if (list?.indent === indent && list.node.localName !== tag) {
        lists.pop();
        list = lists.at(-1);
      }
      if (list?.indent !== indent) {
        const node = element(tag);
        if (tag === "ol") node.start = parseInt(item[2], 10);
        (list ? list.node.lastElementChild : root).append(node);
        list = { indent, node };
        lists.push(list);
      }
      const li = element("li");
      addInline(li, item[3]);
      list.node.append(li);
      paragraph = li;
      continue;
    }

    const heading = line.match(HEADING);
    if (heading) {
      lists = [];
      const node = element("h3");
      addInline(node, heading[1]);
      root.append(node);
      paragraph = null;
      continue;
    }

    if (paragraph) {
      paragraph.append(" ");
    } else {
      const parent = container(indent);
      paragraph = element("p");
      parent.append(paragraph);
    }
    addInline(paragraph, line.trim());
  }
  return root;
}
