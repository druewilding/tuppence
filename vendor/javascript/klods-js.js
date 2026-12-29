// src/core.ts
var VOID_TAGS = /* @__PURE__ */ new Set([
  "area",
  "base",
  "br",
  "col",
  "embed",
  "hr",
  "img",
  "input",
  "link",
  "meta",
  "source",
  "track",
  "wbr"
]);
var RAW = /* @__PURE__ */ Symbol("klods.raw");
function raw(html) {
  return { [RAW]: true, html };
}
function isRaw(value) {
  return typeof value === "object" && value !== null && value[RAW] === true;
}
function escapeHtml(str) {
  return str.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}
function escapeAttr(str) {
  return str.replace(/&/g, "&amp;").replace(/"/g, "&quot;");
}
function classNames(input2) {
  if (!input2) return "";
  if (typeof input2 === "string") return input2.trim();
  if (Array.isArray(input2)) return input2.filter(Boolean).join(" ").trim();
  return Object.entries(input2).filter(([, v]) => Boolean(v)).map(([k]) => k).join(" ").trim();
}
function mergeClasses(...inputs) {
  return inputs.map((c) => classNames(c)).filter(Boolean).join(" ");
}
function styleToString(style) {
  if (typeof style === "string") return style;
  return Object.entries(style).filter(([, v]) => v !== void 0 && v !== null && v !== "").map(([k, v]) => `${k.replace(/[A-Z]/g, (m) => `-${m.toLowerCase()}`)}:${String(v)}`).join(";");
}
function flattenChildren(children) {
  const out = [];
  const stack2 = Array.isArray(children) ? [...children] : [children];
  while (stack2.length) {
    const next = stack2.shift();
    if (Array.isArray(next)) stack2.unshift(...next);
    else if (next !== null && next !== void 0 && next !== false && next !== true) out.push(next);
  }
  return out;
}
var KlodsNode = class _KlodsNode {
  tag;
  attrs;
  children;
  constructor(tag, attrs = {}, children = []) {
    this.tag = tag;
    this.attrs = attrs;
    if (VOID_TAGS.has(tag)) {
      this.children = [];
    } else {
      this.children = Array.isArray(children) ? children : [children];
    }
  }
  /** Render to a real DOM element. If `target` is given, append to it. */
  render(target) {
    const el2 = document.createElement(this.tag);
    for (const [name, value] of Object.entries(this.attrs)) {
      if (value === void 0 || value === null || value === false) continue;
      if (name === "children") continue;
      if (name === "class") {
        const cls = classNames(value);
        if (cls) el2.setAttribute("class", cls);
        continue;
      }
      if (name === "style") {
        el2.setAttribute("style", styleToString(value));
        continue;
      }
      if (name.startsWith("on") && typeof value === "function") {
        el2.addEventListener(name.slice(2).toLowerCase(), value);
        continue;
      }
      if (value === true) {
        el2.setAttribute(name, "");
        continue;
      }
      el2.setAttribute(name, String(value));
    }
    for (const child of flattenChildren(this.children)) {
      if (child instanceof _KlodsNode) el2.appendChild(child.render());
      else if (typeof child === "object" && child !== null && "nodeType" in child) {
        el2.appendChild(child);
      } else if (isRaw(child)) {
        const tpl = document.createElement("template");
        tpl.innerHTML = child.html;
        el2.appendChild(tpl.content);
      } else {
        el2.appendChild(document.createTextNode(String(child)));
      }
    }
    if (target) target.appendChild(el2);
    return el2;
  }
  /** Render to a string of HTML. */
  toString() {
    const parts = [`<${this.tag}`];
    for (const [name, value] of Object.entries(this.attrs)) {
      if (value === void 0 || value === null || value === false) continue;
      if (name === "children") continue;
      if (name.startsWith("on") && typeof value === "function") continue;
      if (name === "class") {
        const cls = classNames(value);
        if (cls) parts.push(` class="${escapeAttr(cls)}"`);
        continue;
      }
      if (name === "style") {
        parts.push(` style="${escapeAttr(styleToString(value))}"`);
        continue;
      }
      if (value === true) {
        parts.push(` ${name}`);
        continue;
      }
      parts.push(` ${name}="${escapeAttr(String(value))}"`);
    }
    if (VOID_TAGS.has(this.tag)) {
      parts.push(" />");
      return parts.join("");
    }
    parts.push(">");
    for (const child of flattenChildren(this.children)) {
      if (child instanceof _KlodsNode) parts.push(child.toString());
      else if (isRaw(child)) parts.push(child.html);
      else if (typeof child === "object" && child !== null && "outerHTML" in child) {
        parts.push(child.outerHTML);
      } else {
        parts.push(escapeHtml(String(child)));
      }
    }
    parts.push(`</${this.tag}>`);
    return parts.join("");
  }
};
function isPropsArg(value) {
  if (value === null || value === void 0) return false;
  if (typeof value !== "object") return false;
  if (Array.isArray(value)) return false;
  if (isRaw(value)) return false;
  const proto = Object.getPrototypeOf(value);
  return proto === Object.prototype || proto === null;
}
function normalizeArgs(a2, b) {
  if (b !== void 0 || isPropsArg(a2) || a2 === null) {
    return [a2 ?? {}, b];
  }
  return [{}, a2];
}
function el(tag, a2, b) {
  const [attrs, children] = normalizeArgs(a2, b);
  return new KlodsNode(tag, attrs, children ?? []);
}
function tagBuilder(tagName) {
  const fn = (a2, b) => {
    const [attrs, children] = normalizeArgs(a2, b);
    return new KlodsNode(tagName, attrs, children ?? []);
  };
  return fn;
}
function builder(options) {
  const { tag, base, modifiers = {} } = options;
  const modifierMap = modifiers;
  const fn = (a2, b) => {
    const [props, children] = normalizeArgs(a2, b);
    const userProps = props;
    const modClasses = [];
    const passthrough = {};
    for (const [key, value] of Object.entries(userProps)) {
      const m = modifierMap[key];
      if (m !== void 0) {
        if (typeof m === "function") {
          const c = m(value);
          if (c) modClasses.push(c);
        } else if (value) {
          modClasses.push(m);
        }
      } else {
        passthrough[key] = value;
      }
    }
    const finalClass = mergeClasses(base, ...modClasses, userProps.class);
    const resolvedChildren = children !== void 0 ? children : userProps.children ?? [];
    delete passthrough.children;
    return new KlodsNode(tag, { ...passthrough, class: finalClass || void 0 }, resolvedChildren);
  };
  return fn;
}

// src/components/alert.ts
var alertBase = builder({
  tag: "div",
  base: "klods-alert",
  modifiers: {
    variant: (v) => v && v !== "default" ? `klods-alert--${v}` : void 0
  }
});
function alert(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  const merged = { role: "alert", ...props };
  return alertBase(merged, children);
}

// src/icons.ts
var SIZE_PX = { small: 12, medium: 20, large: 32 };
function makeIcon(svgInner, viewBox) {
  return function(props) {
    const { size = "medium", label: label2, class: extraClass, ...rest } = props ?? {};
    const px = SIZE_PX[size];
    const aria = label2 ? { "aria-label": label2, role: "img" } : { "aria-hidden": "true" };
    return el(
      "span",
      {
        ...rest,
        ...aria,
        class: classNames(["klods-icon", classNames(extraClass)]) || void 0
      },
      raw(
        `<svg width="${px}" height="${px}" viewBox="${viewBox}" fill="none" xmlns="http://www.w3.org/2000/svg">${svgInner}</svg>`
      )
    );
  };
}
var branchIcon = makeIcon(
  '<g stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="4" cy="3.5" r="1.75"/><circle cx="4" cy="12.5" r="1.75"/><circle cx="11" cy="4.5" r="1.75"/><path d="M4 5.25v5.5"/><path d="M11 6.25c0 2.5-7 2-7 4.5"/></g>',
  "0 0 16 16"
);
var branchPlusIcon = makeIcon(
  '<g stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="4" cy="3.5" r="1.75"/><circle cx="4" cy="12.5" r="1.75"/><circle cx="10.5" cy="4.5" r="1.75"/><path d="M4 5.25v5.5"/><path d="M10.5 6.25c0 2.5-6.5 2-6.5 4.5"/><path d="M12.5 9.5v5M10 12h5"/></g>',
  "0 0 16 16"
);
var checkCircleIcon = makeIcon(
  '<circle cx="8" cy="8" r="6" stroke="currentColor" stroke-width="1.5"/><path stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" d="M5 8l2 2.5 4-4"/>',
  "0 0 16 16"
);
var chevDownIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M2 5l6 6 6-6"/>',
  "0 0 16 16"
);
var chevLeftIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M11 2l-6 6 6 6"/>',
  "0 0 16 16"
);
var chevRightIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M5 2l6 6-6 6"/>',
  "0 0 16 16"
);
var chevUpIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M2 11l6-6 6 6"/>',
  "0 0 16 16"
);
var closeIcon = makeIcon(
  '<path stroke="currentColor" stroke-linecap="round" stroke-width="1.75" d="M4 4l8 8M12 4L4 12"/>',
  "0 0 16 16"
);
var copyIcon = makeIcon(
  '<rect x="5" y="5" width="8" height="8" rx="1.5" stroke="currentColor" stroke-width="1.5"/><path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M11 5V3.5A1.5 1.5 0 009.5 2h-6A1.5 1.5 0 002 3.5v6A1.5 1.5 0 003.5 11H5"/>',
  "0 0 16 16"
);
var dangerCircleIcon = makeIcon(
  '<circle cx="8" cy="8" r="6" stroke="currentColor" stroke-width="1.5"/><path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" d="M5.5 5.5l5 5M10.5 5.5l-5 5"/>',
  "0 0 16 16"
);
var downloadIcon = makeIcon(
  '<g stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2v8.5"/><path d="M4.75 7.25L8 10.5l3.25-3.25"/><path d="M2.5 10.5v3h11v-3"/></g>',
  "0 0 16 16"
);
var editIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M11.3 2a2 2 0 112.8 2.8L5 13.8l-3.5 1 1-3.5L11.3 2z"/>',
  "0 0 16 16"
);
var externalLinkIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M9 3h4v4M13 3L7 9"/><path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M6 4H4a1 1 0 00-1 1v7a1 1 0 001 1h7a1 1 0 001-1v-2"/>',
  "0 0 16 16"
);
var eyeIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M1 8s2.5-5 7-5 7 5 7 5-2.5 5-7 5-7-5-7-5z"/><circle cx="8" cy="8" r="2" stroke="currentColor" stroke-width="1.5"/>',
  "0 0 16 16"
);
var eyeOffIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" d="M2 2l12 12"/><path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M4 5.3C2.4 6.5 1 8 1 8s2.5 5 7 5c1.4 0 2.7-.4 3.8-1M9 3.3C11.6 4 14.2 6.2 15 8a12 12 0 01-2 2.7"/><path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" d="M9.8 9.8A2 2 0 016.2 6.2"/>',
  "0 0 16 16"
);
var fetchIcon = makeIcon(
  '<g stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2v7.5" stroke-dasharray="1.6 1.6"/><path d="M5 8.5l3 3 3-3"/><path d="M3 14h10"/></g>',
  "0 0 16 16"
);
var folderIcon = makeIcon(
  '<g stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M2 4.25c0-.55.45-1 1-1h3.25L7.75 5H13c.55 0 1 .45 1 1v6.75c0 .55-.45 1-1 1H3c-.55 0-1-.45-1-1z"/></g>',
  "0 0 16 16"
);
var infoCircleIcon = makeIcon(
  '<circle cx="8" cy="8" r="6" stroke="currentColor" stroke-width="1.5"/><path stroke="currentColor" stroke-width="1" stroke-linecap="round" d="M8 7.5v3.5"/><circle cx="8" cy="5.5" r="0.75" fill="currentColor"/>',
  "0 0 16 16"
);
var menuIcon = makeIcon(
  '<rect y="3" width="20" height="2" rx="1" fill="currentColor"/><rect y="9" width="20" height="2" rx="1" fill="currentColor"/><rect y="15" width="20" height="2" rx="1" fill="currentColor"/>',
  "0 0 20 20"
);
var plusIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="2" stroke-linecap="round" d="M8 3v10M3 8h10"/>',
  "0 0 16 16"
);
var searchIcon = makeIcon(
  '<circle cx="7" cy="7" r="4.5" stroke="currentColor" stroke-width="1.5"/><path stroke="currentColor" stroke-width="1.75" stroke-linecap="round" d="M10.5 10.5L14 14"/>',
  "0 0 16 16"
);
var trashIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M2 5h12M6 5V4a1 1 0 011-1h2a1 1 0 011 1v1"/><path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" d="M4.5 5l.7 7.5a1 1 0 001 .9h3.6a1 1 0 001-.9L11.5 5"/>',
  "0 0 16 16"
);
var uploadIcon = makeIcon(
  '<g stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M8 10.5V2"/><path d="M4.75 5.25L8 2l3.25 3.25"/><path d="M2.5 10.5v3h11v-3"/></g>',
  "0 0 16 16"
);
var userIcon = makeIcon(
  '<circle cx="8" cy="6" r="2.5" stroke="currentColor" stroke-width="1.5"/><path stroke="currentColor" stroke-width="1.5" stroke-linecap="round" d="M2.5 14c0-2.8 2.5-5 5.5-5s5.5 2.2 5.5 5"/>',
  "0 0 16 16"
);
var warningIcon = makeIcon(
  '<path stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M8 2L1.5 13.5h13L8 2z"/><path stroke="currentColor" stroke-width="1" stroke-linecap="round" d="M8 7v3"/><circle cx="8" cy="12" r="0.75" fill="currentColor"/>',
  "0 0 16 16"
);

// src/components/avatar.ts
function avatar(props) {
  const { src, name, size = "medium", class: extraClass, ...rest } = props ?? {};
  const hasInitials = !src && !!name;
  const cls = classNames([
    "klods-avatar",
    size !== "medium" ? `klods-avatar--${size}` : "",
    hasInitials ? "klods-avatar--initials" : "",
    classNames(extraClass)
  ]) || void 0;
  let content2;
  if (src) {
    content2 = el("img", { src, alt: name ?? "", class: "klods-avatar__img" });
  } else if (name) {
    const initials = name.trim().split(/\s+/).slice(0, 2).map((w) => w[0]?.toUpperCase() ?? "").join("");
    content2 = el("span", { "aria-hidden": "true" }, initials);
  } else {
    content2 = userIcon({ size: size === "small" ? "small" : "medium" });
  }
  return el(
    "span",
    {
      ...rest,
      class: cls,
      ...hasInitials ? { role: "img", "aria-label": name } : {}
    },
    content2
  );
}

// src/components/badge.ts
var badge = builder({
  tag: "span",
  base: "klods-badge",
  modifiers: {
    variant: (v) => v && v !== "default" ? `klods-badge--${v}` : void 0,
    outline: (v) => v ? "klods-badge--outline" : void 0,
    truncate: (v) => v ? "klods-badge--truncate" : void 0
  }
});

// src/components/box.ts
var box = builder({ tag: "div", base: "klods-box" });

// src/components/breadcrumb.ts
function crumb(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  const { href, ...rest } = props ?? {};
  return el("li", { "data-crumb-href": href, ...rest }, children);
}
function breadcrumbs(crumbs, attrs) {
  const items = crumbs.map((crumbNode, i) => {
    const isLast = i === crumbs.length - 1;
    const href = crumbNode.attrs["data-crumb-href"];
    const {
      "data-crumb-href": _href,
      class: extraClass2,
      ...restAttrs2
    } = crumbNode.attrs;
    const content2 = href && !isLast ? [el("a", { href, class: "klods-breadcrumb__link" }, crumbNode.children)] : crumbNode.children;
    return new KlodsNode(
      "li",
      {
        ...restAttrs2,
        class: classNames(["klods-breadcrumb__item", classNames(extraClass2)]) || void 0,
        ...isLast ? { "aria-current": "page" } : {}
      },
      content2
    );
  });
  const { class: extraClass, "aria-label": ariaLabel, ...restAttrs } = attrs ?? {};
  return el(
    "nav",
    {
      ...restAttrs,
      "aria-label": ariaLabel ?? "Breadcrumb",
      class: classNames(extraClass) || void 0
    },
    el("ol", { class: "klods-breadcrumb__list" }, items)
  );
}

// src/components/button.ts
var buttonModifiers = {
  variant: (v) => v === "ghost-danger" ? "klods-button--ghost klods-button--danger" : v && v !== "default" ? `klods-button--${v}` : void 0,
  size: (s) => s === "small" ? "klods-button--sm" : s === "large" ? "klods-button--lg" : void 0
};
var buttonBase = builder({ tag: "button", base: "klods-button", modifiers: buttonModifiers });
var linkBase = builder({ tag: "a", base: "klods-button", modifiers: buttonModifiers });
function button(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  if (props.href) {
    return linkBase(props, children);
  }
  return buttonBase({ type: "button", ...props }, children);
}

// src/components/card.ts
var card = builder({
  tag: "div",
  base: "klods-card",
  modifiers: { elevated: "klods-card--elevated", clickable: "klods-card--clickable" }
});
var cardTitle = builder({ tag: "h3", base: "klods-card__title" });
var cardBody = builder({ tag: "div", base: "klods-card__body" });
var cardFooter = builder({ tag: "div", base: "klods-card__footer" });
var cardLinkAnchor = builder({ tag: "a", base: "klods-card__link" });
var cardLinkButton = builder({ tag: "button", base: "klods-card__link" });
function cardLink(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  if (props.href) {
    return cardLinkAnchor(props, children);
  }
  return cardLinkButton({ type: "button", ...props }, children);
}

// src/components/code.ts
function codeBlock(a2, b) {
  const [{ class: extraClass, ...attrs }, content2] = normalizeArgs(a2, b);
  return el(
    "pre",
    { ...attrs, class: classNames(["klods-pre", classNames(extraClass)]) || void 0 },
    el("code", {}, content2)
  );
}
function inlineCode(a2, b) {
  const [{ class: extraClass, ...attrs }, content2] = normalizeArgs(a2, b);
  return el(
    "code",
    { ...attrs, class: classNames(["klods-code", classNames(extraClass)]) || void 0 },
    content2
  );
}
var kbd = builder({ tag: "kbd", base: "klods-kbd" });
var samp = builder({ tag: "samp", base: "klods-samp" });
var varEl = builder({ tag: "var", base: "klods-var" });

// src/components/details.ts
var details = builder({ tag: "details", base: "klods-details" });
var summary = tagBuilder("summary");

// src/components/dl.ts
var dl = builder({
  tag: "dl",
  base: "klods-dl",
  modifiers: { inline: "klods-dl--inline" }
});
var dt = builder({ tag: "dt", base: "klods-dt" });
var dd = builder({ tag: "dd", base: "klods-dd" });

// src/components/eyebrow.ts
var eyebrow = builder({
  tag: "p",
  base: "klods-eyebrow",
  modifiers: {
    variant: (v) => v && v !== "default" ? `klods-eyebrow--${v}` : void 0
  }
});

// src/components/_utils.ts
function slugId(prefix, text2) {
  const safe = text2 ?? "";
  const slug = safe.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
  if (slug) return `${prefix}-${slug}`;
  let h = 5381;
  for (let i = 0; i < safe.length; i++) h = (h << 5) + h + safe.charCodeAt(i) | 0;
  return `${prefix}-${(h >>> 0).toString(36)}`;
}

// src/components/form.ts
var form = builder({ tag: "form", base: "klods-form" });
var FORM_CONTROLS = /* @__PURE__ */ new Set(["input", "select", "textarea"]);
function patchAriaAttrs(node, attrs) {
  if (FORM_CONTROLS.has(node.tag)) {
    return new KlodsNode(node.tag, { ...node.attrs, ...attrs }, node.children);
  }
  const patchedChildren = node.children.map(
    (child) => child instanceof KlodsNode && FORM_CONTROLS.has(child.tag) ? new KlodsNode(child.tag, { ...child.attrs, ...attrs }, child.children) : child
  );
  return new KlodsNode(node.tag, node.attrs, patchedChildren);
}
function field(props, renderInput) {
  const { label: labelText, id: explicitId, help, error, required, invalid, class: extraClass, ...rest } = props;
  const id = explicitId ?? slugId("klods-field", labelText);
  const helpId = help ? `${id}-help` : void 0;
  const errorId = error ? `${id}-error` : void 0;
  const isInvalid = invalid ?? !!error;
  const describedBy = isInvalid ? errorId : helpId;
  const inputNode = renderInput(id);
  const patchedInput = patchAriaAttrs(inputNode, {
    ...describedBy ? { "aria-describedby": describedBy } : {},
    ...isInvalid ? { "aria-invalid": "true" } : {}
  });
  const fieldClass = classNames([
    "klods-field",
    isInvalid ? "klods-field--invalid" : "",
    classNames(extraClass)
  ]);
  const children = [
    el("label", { for: id, class: `klods-label${required ? " klods-label--required" : ""}` }, labelText),
    patchedInput
  ];
  if (help) children.push(el("p", { id: helpId, class: "klods-help" }, help));
  if (error) children.push(el("p", { id: errorId, class: "klods-error", role: "alert" }, error));
  return el("div", { ...rest, class: fieldClass || void 0 }, children);
}
function input(props) {
  const { type, class: extraClass, oninput: userOninput, ...rest } = props;
  const cls = (extra) => classNames(["klods-input", extra, classNames(extraClass)]) || void 0;
  const id = rest.id ?? slugId(
    "klods-input",
    rest["aria-label"] ?? rest.placeholder ?? type ?? "field"
  );
  if (type === "range") {
    const initial = rest.value ?? "50";
    return el("span", { class: cls("klods-input--range") }, [
      el("input", {
        type: "range",
        ...rest,
        id,
        oninput: (e) => {
          const inp = e.target;
          inp.closest(".klods-input--range")?.querySelector("output")?.textContent !== void 0 && (inp.closest(".klods-input--range").querySelector("output").textContent = inp.value);
          userOninput?.(e);
        }
      }),
      el("output", { for: id }, initial)
    ]);
  }
  if (type === "color") {
    const initial = rest.value ?? "#000000";
    return el("span", { class: cls("klods-input--color") }, [
      el("input", {
        type: "color",
        ...rest,
        id,
        oninput: (e) => {
          const inp = e.target;
          const hex = inp.value;
          const hexInp = inp.closest(".klods-input--color")?.querySelector(".klods-color-hex");
          if (hexInp) hexInp.value = hex;
          userOninput?.(e);
        }
      }),
      el("input", {
        type: "text",
        class: "klods-color-hex",
        value: initial,
        maxlength: "7",
        spellcheck: "false",
        "aria-label": "Hex color value",
        oninput: (e) => {
          const hexInp = e.target;
          if (/^#[0-9a-fA-F]{6}$/.test(hexInp.value)) {
            const colorInp = hexInp.closest(".klods-input--color")?.querySelector('[type="color"]');
            if (colorInp) {
              colorInp.value = hexInp.value;
              colorInp.dispatchEvent(new Event("input", { bubbles: true }));
            }
          }
        }
      })
    ]);
  }
  return new KlodsNode("input", {
    type,
    ...rest,
    oninput: userOninput,
    id,
    class: cls("")
  });
}
var selectEl = builder({ tag: "select", base: "klods-select" });
function select(a2, b) {
  const [attrs, children] = normalizeArgs(a2, b);
  return el("div", { class: "klods-select-wrapper" }, selectEl(attrs, children));
}
var option = tagBuilder("option");
var textarea = builder({ tag: "textarea", base: "klods-textarea" });
function checkbox(props) {
  const {
    label: labelText,
    name,
    value,
    checked,
    disabled,
    required,
    form: form2,
    autofocus,
    class: extraClass,
    ...rest
  } = props;
  const inputAttrs = { type: "checkbox" };
  if (name !== void 0) inputAttrs.name = name;
  if (value !== void 0) inputAttrs.value = value;
  if (checked) inputAttrs.checked = true;
  if (disabled) inputAttrs.disabled = true;
  if (required) inputAttrs.required = true;
  if (form2 !== void 0) inputAttrs.form = form2;
  if (autofocus) inputAttrs.autofocus = true;
  return el(
    "label",
    { ...rest, class: classNames(["klods-checkbox", classNames(extraClass)]) || void 0 },
    [el("input", inputAttrs), el("span", {}, labelText)]
  );
}
function radio(props) {
  const {
    label: labelText,
    name,
    value,
    checked,
    disabled,
    required,
    form: form2,
    autofocus,
    class: extraClass,
    ...rest
  } = props;
  const inputAttrs = { type: "radio" };
  if (name !== void 0) inputAttrs.name = name;
  if (value !== void 0) inputAttrs.value = value;
  if (checked) inputAttrs.checked = true;
  if (disabled) inputAttrs.disabled = true;
  if (required) inputAttrs.required = true;
  if (form2 !== void 0) inputAttrs.form = form2;
  if (autofocus) inputAttrs.autofocus = true;
  return el(
    "label",
    { ...rest, class: classNames(["klods-radio", classNames(extraClass)]) || void 0 },
    [el("input", inputAttrs), el("span", {}, labelText)]
  );
}
function radioGroup(props, children) {
  const { legend: legendText, class: extraClass, ...rest } = props;
  const legendId = legendText ? slugId("klods-rg", legendText) : void 0;
  const cls = classNames(["klods-field", classNames(extraClass)]) || void 0;
  return el("div", { ...rest, class: cls, role: "group", ...legendId ? { "aria-labelledby": legendId } : {} }, [
    legendText ? el("p", { id: legendId, class: "klods-label" }, legendText) : null,
    ...children
  ]);
}
function switchInput(props) {
  const { label: labelText, name, value, checked, disabled, reverse, class: extraClass, ...rest } = props;
  const inputAttrs = {
    type: "checkbox",
    class: "klods-switch__input",
    role: "switch"
  };
  if (name !== void 0) inputAttrs.name = name;
  if (value !== void 0) inputAttrs.value = value;
  if (checked) inputAttrs.checked = true;
  if (disabled) inputAttrs.disabled = true;
  return el(
    "label",
    {
      ...rest,
      class: classNames([
        "klods-switch",
        reverse ? "klods-switch--reverse" : "",
        classNames(extraClass)
      ]) || void 0
    },
    [
      el("input", inputAttrs),
      el("span", { class: "klods-switch__track" }),
      el("span", { class: "klods-switch__label" }, labelText)
    ]
  );
}

// src/components/input-stack.ts
function inputStack(a2, b) {
  const [{ class: extraClass, ...rest }, children] = normalizeArgs(a2, b);
  return el(
    "div",
    { role: "group", ...rest, class: classNames(["klods-input-stack", classNames(extraClass)]) },
    children
  );
}

// src/components/link.ts
var link = builder({
  tag: "a",
  base: "klods-link",
  modifiers: {
    plain: "klods-link--plain"
  }
});

// src/components/list.ts
var list = builder({
  tag: "ul",
  base: "klods-list",
  modifiers: {
    flush: "klods-list--flush"
  }
});
function listItem(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  const { lead: lead2, trail, href, class: extraClass, ...rest } = props ?? {};
  const liCls = classNames([
    "klods-list__item",
    href !== void 0 ? "klods-list__item--link" : "",
    classNames(extraClass)
  ]) || void 0;
  const hasSlots = lead2 !== void 0 || trail !== void 0;
  const buildSlots = () => {
    const parts = [];
    if (lead2 !== void 0) parts.push(el("span", { class: "klods-list__lead" }, lead2));
    parts.push(el("span", { class: "klods-list__content" }, children ?? []));
    if (trail !== void 0) parts.push(el("span", { class: "klods-list__trail" }, trail));
    return parts;
  };
  if (href !== void 0) {
    const linkContent = hasSlots ? buildSlots() : children ?? [];
    return el("li", { class: liCls }, [el("a", { href, class: "klods-list__link", ...rest }, linkContent)]);
  }
  if (hasSlots) return el("li", { ...rest, class: liCls }, buildSlots());
  return el("li", { ...rest, class: liCls }, children ?? []);
}
var steps = builder({
  tag: "ol",
  base: "klods-list klods-list--steps",
  modifiers: {
    flush: "klods-list--flush"
  }
});
function step(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  const { done, current, href, doneLabel = "done", class: extraClass, ...rest } = props;
  const action = href !== void 0 || rest.onClick !== void 0;
  const liClass = mergeClasses(
    "klods-list__item",
    action ? "klods-list__item--link" : void 0,
    done ? "klods-list__item--done" : void 0,
    current ? "klods-list__item--current" : void 0,
    extraClass
  );
  const content2 = [
    el("span", { class: "klods-list__content" }, children),
    done ? el("span", { class: "klods-sr-only" }, ` (${doneLabel})`) : void 0
  ];
  const ariaCurrent = current ? "step" : void 0;
  if (href !== void 0) {
    return el("li", { class: liClass }, [
      el("a", { href, class: "klods-list__link", "aria-current": ariaCurrent, ...rest }, content2)
    ]);
  }
  if (action) {
    return el("li", { class: liClass }, [
      el("button", { type: "button", class: "klods-list__link", "aria-current": ariaCurrent, ...rest }, content2)
    ]);
  }
  return el("li", { "aria-current": ariaCurrent, ...rest, class: liClass }, content2);
}

// src/html.ts
var a = tagBuilder("a");
var span = tagBuilder("span");
var strong = tagBuilder("strong");
var em = tagBuilder("em");
var small = tagBuilder("small");
var code = tagBuilder("code");
var mark = tagBuilder("mark");
var sub = tagBuilder("sub");
var sup = tagBuilder("sup");
var time = tagBuilder("time");
var div = tagBuilder("div");
var p = tagBuilder("p");
var pre = tagBuilder("pre");
var blockquote = tagBuilder("blockquote");
var article = tagBuilder("article");
var figure = tagBuilder("figure");
var figcaption = tagBuilder("figcaption");
var hr = tagBuilder("hr");
var br = tagBuilder("br");
var h1 = tagBuilder("h1");
var h2 = tagBuilder("h2");
var h3 = tagBuilder("h3");
var h4 = tagBuilder("h4");
var h5 = tagBuilder("h5");
var h6 = tagBuilder("h6");
var ul = tagBuilder("ul");
var ol = tagBuilder("ol");
var li = tagBuilder("li");
var label = tagBuilder("label");
var fieldset = tagBuilder("fieldset");
var legend = tagBuilder("legend");
var img = tagBuilder("img");
var video = tagBuilder("video");
var audio = tagBuilder("audio");
var source = tagBuilder("source");
var iframe = tagBuilder("iframe");

// src/components/menu.ts
var menuBase = builder({ tag: "div", base: "klods-menu" });
function menu(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  return menuBase({ role: "menu", ...props }, children);
}
function menuItem(a2, b) {
  const [{ shortcut, submenu, class: extraClass, ...rest }, children] = normalizeArgs(a2, b);
  return el(
    "button",
    {
      type: "button",
      role: "menuitem",
      "aria-haspopup": submenu ? "menu" : void 0,
      "aria-expanded": submenu ? "false" : void 0,
      ...rest,
      class: classNames(["klods-menu__item", classNames(extraClass)])
    },
    [
      span({ class: "klods-menu__label" }, children),
      shortcut ? span({ class: "klods-menu__shortcut" }, shortcut) : null,
      submenu ? span({ class: "klods-menu__arrow", "aria-hidden": "true" }, "\u203A") : null
    ]
  );
}
function menuSeparator(props) {
  return el("div", {
    role: "separator",
    ...props,
    class: classNames(["klods-menu__separator", classNames(props?.class)])
  });
}
var closeOpenMenu = null;
var openMenuTrigger = null;
var EDGE = 4;
var BUTTON_GAP = 4;
var SUBMENU_GAP = 2;
function place(menuEl, x, y, altX = x, altY = y) {
  const { innerWidth, innerHeight } = window;
  const { width, height } = menuEl.getBoundingClientRect();
  const left = x + width > innerWidth - EDGE ? altX : x;
  const top = y + height > innerHeight - EDGE ? altY : y;
  menuEl.style.left = `${Math.max(EDGE, Math.min(left, innerWidth - width - EDGE))}px`;
  menuEl.style.top = `${Math.max(EDGE, Math.min(top, innerHeight - height - EDGE))}px`;
}
var nameOf = (node) => (node?.getAttribute("aria-label") ?? node?.textContent)?.trim() || void 0;
var entries = (menuEl) => [
  ...menuEl.querySelectorAll(":scope > .klods-menu__item:not(:disabled)")
];
function showMenu(event, items) {
  event.preventDefault();
  const origin = event.currentTarget instanceof Element ? event.currentTarget : null;
  const trigger = event.type === "contextmenu" ? null : origin;
  if (closeOpenMenu && trigger && trigger === openMenuTrigger) {
    closeOpenMenu();
    return;
  }
  closeOpenMenu?.();
  const returnFocus = document.activeElement instanceof HTMLElement ? document.activeElement : null;
  const clicked = origin ?? (event.target instanceof Element ? event.target : null);
  const host = clicked?.closest("dialog[open]") ?? document.body;
  const namedAfter = trigger ?? (origin?.matches("button") ? origin : null);
  const panels = [];
  const submenus = /* @__PURE__ */ new WeakMap();
  function closeFrom(level) {
    while (panels.length > level) {
      const { el: panel, opener } = panels.pop();
      panel.remove();
      opener?.classList.remove("klods-menu__item--open");
      opener?.setAttribute("aria-expanded", "false");
    }
  }
  function openPanel(list2, level, opener) {
    closeFrom(level);
    const name = nameOf(opener?.querySelector(".klods-menu__label") ?? namedAfter);
    const panel = menu(
      // A popover, so it shows in the top layer, above everything else
      { class: "klods-menu--floating", popover: "manual", "aria-label": name },
      list2.map(
        (item) => item === "-" ? menuSeparator() : menuItem(
          { shortcut: item.shortcut, submenu: Boolean(item.items), disabled: item.disabled || void 0 },
          item.label
        )
      )
    ).render(host);
    panel.showPopover?.();
    const buttons = [...panel.querySelectorAll(".klods-menu__item")];
    list2.filter((item) => item !== "-").forEach((item, i) => {
      const b = buttons[i];
      b.addEventListener("pointerenter", () => {
        if (b.disabled || !item.items) closeFrom(level + 1);
        if (b.disabled) return;
        b.focus();
        if (item.items) openSub(b, level);
      });
      if (item.items) {
        submenus.set(b, item.items);
        b.addEventListener("click", () => openSub(b, level, true));
      } else {
        b.addEventListener("click", () => {
          close();
          item.run?.();
        });
      }
    });
    panels[level] = { el: panel, opener };
    return panel;
  }
  function openSub(opener, level, focus = false) {
    if (panels[level + 1]?.opener !== opener) {
      const panel = openPanel(submenus.get(opener), level + 1, opener);
      const rect = opener.getBoundingClientRect();
      const { width: width2, height: height2 } = panel.getBoundingClientRect();
      place(
        panel,
        rect.right + SUBMENU_GAP,
        rect.top - EDGE,
        rect.left - width2 - SUBMENU_GAP,
        rect.bottom + EDGE - height2
      );
      opener.classList.add("klods-menu__item--open");
      opener.setAttribute("aria-expanded", "true");
    }
    if (focus) entries(panels[level + 1].el)[0]?.focus();
  }
  const root = openPanel(items, 0, null);
  const { width, height } = root.getBoundingClientRect();
  if (trigger) {
    const rect = trigger.getBoundingClientRect();
    place(root, rect.left, rect.bottom + BUTTON_GAP, rect.right - width, rect.top - height - BUTTON_GAP);
    trigger.setAttribute("aria-expanded", "true");
  } else {
    const { clientX = 0, clientY = 0 } = event;
    place(root, clientX, clientY, clientX, clientY - height);
  }
  entries(root)[0]?.focus();
  const levelOf = (node) => panels.findIndex((panel) => node instanceof Node && panel.el.contains(node));
  function onKey(keyEvent) {
    const { key } = keyEvent;
    const level = levelOf(document.activeElement);
    if (key === "Tab") return close();
    if (level === -1) {
      if (key === "Escape") close();
      return;
    }
    if (!["Escape", "ArrowDown", "ArrowUp", "ArrowRight", "ArrowLeft"].includes(key)) return;
    keyEvent.preventDefault();
    keyEvent.stopPropagation();
    const active = document.activeElement;
    if (key === "Escape" || key === "ArrowLeft") {
      if (level === 0) {
        if (key === "Escape") close();
        return;
      }
      const { opener } = panels[level];
      closeFrom(level);
      opener?.focus();
    } else if (key === "ArrowRight") {
      if (submenus.has(active)) openSub(active, level, true);
    } else {
      const all = entries(panels[level].el);
      const step2 = key === "ArrowDown" ? 1 : -1;
      all[(all.indexOf(active) + step2 + all.length) % all.length]?.focus();
    }
  }
  function onPointer(pointerEvent) {
    if (trigger && pointerEvent.target instanceof Node && trigger.contains(pointerEvent.target)) return;
    if (levelOf(pointerEvent.target) === -1) close();
  }
  function onScroll(scrollEvent) {
    if (levelOf(scrollEvent.target) === -1) close();
  }
  function close() {
    const focusInMenu = levelOf(document.activeElement) !== -1;
    closeFrom(0);
    trigger?.setAttribute("aria-expanded", "false");
    if (focusInMenu) returnFocus?.focus({ preventScroll: true });
    document.removeEventListener("keydown", onKey, true);
    document.removeEventListener("pointerdown", onPointer, true);
    document.removeEventListener("scroll", onScroll, true);
    window.removeEventListener("resize", close);
    window.removeEventListener("blur", close);
    closeOpenMenu = null;
    openMenuTrigger = null;
  }
  document.addEventListener("keydown", onKey, true);
  document.addEventListener("pointerdown", onPointer, true);
  document.addEventListener("scroll", onScroll, true);
  window.addEventListener("resize", close);
  window.addEventListener("blur", close);
  closeOpenMenu = close;
  openMenuTrigger = trigger;
}

// src/components/modal.ts
function modal(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  const { open, class: extraClass, ...rest } = props ?? {};
  const attrs = {
    ...rest,
    class: classNames(["klods-modal", classNames(extraClass)]) || void 0
  };
  if (open) attrs.open = true;
  return el("dialog", attrs, children ?? []);
}
var modalPanel = builder({ tag: "div", base: "klods-modal__panel" });
var modalHeader = builder({ tag: "div", base: "klods-modal__header" });
var modalTitle = builder({ tag: "h2", base: "klods-modal__title" });
var modalBody = builder({ tag: "div", base: "klods-modal__body" });
var modalActions = builder({ tag: "div", base: "klods-modal__actions" });
function modalClose(props) {
  const { class: extraClass, ...rest } = props ?? {};
  return el("button", {
    type: "button",
    "aria-label": "Close",
    onClick: (e) => closeModal(e.currentTarget),
    ...rest,
    class: classNames(["klods-modal__close", classNames(extraClass)]) || void 0
  });
}
function modalDismiss(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  return button(
    {
      onClick: (e) => closeModal(e.currentTarget),
      ...props
    },
    children
  );
}
function modalTrigger(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  return button(
    {
      onClick: (e) => openModal(e.currentTarget.nextElementSibling),
      ...props
    },
    children
  );
}
function openModal(dialogEl) {
  if (!(dialogEl instanceof HTMLDialogElement) || !dialogEl.isConnected || dialogEl.open) return;
  dialogEl.showModal();
}
function closeModal(targetEl) {
  const dialogEl = targetEl instanceof HTMLDialogElement ? targetEl : targetEl.closest("dialog.klods-modal");
  if (!dialogEl?.open) return;
  dialogEl.close();
}

// src/components/nav.ts
var nav = builder({ tag: "nav", base: "klods-nav" });
var navList = builder({ tag: "ul", base: "klods-nav__list" });
var buttonGroup = builder({ tag: "div", base: "klods-button-group" });
function navToggle(a2, b) {
  const [attrs, children] = normalizeArgs(a2, b);
  return el(
    "button",
    { type: "button", "aria-label": "Toggle navigation", class: "klods-nav__toggle", ...attrs },
    children ?? menuIcon()
  );
}
function toggleNav(targetEl) {
  const navEl = targetEl.closest(".klods-nav--collapse");
  if (!navEl) return;
  if (navEl.hasAttribute("data-nav-open")) {
    navEl.removeAttribute("data-nav-open");
  } else {
    navEl.setAttribute("data-nav-open", "");
  }
}
var navLinkBuilder = builder({
  tag: "a",
  base: "klods-nav__link",
  modifiers: { active: "klods-nav__link--active" }
});
function navLink(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  return el("li", {}, [navLinkBuilder(props, children)]);
}

// src/components/progress.ts
function progress(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  const { value, max, label: label2, variant, class: extraClass, ...rest } = props;
  return el(
    "progress",
    {
      ...rest,
      value,
      max,
      "aria-label": label2,
      class: mergeClasses(
        "klods-progress",
        variant && variant !== "default" ? `klods-progress--${variant}` : void 0,
        extraClass
      )
    },
    children
  );
}

// src/components/prose.ts
var prose = builder({ tag: "div", base: "klods-prose" });
var muted = builder({ tag: "span", base: "klods-muted" });
var lead = builder({ tag: "p", base: "klods-lead" });
var textCenter = builder({ tag: "div", base: "klods-text-center" });

// src/components/segmented.ts
function segmented(props) {
  const { name, options, value, label: label2, disabled, class: extraClass, ...rest } = props;
  const items = options.map((option2) => {
    const {
      label: text2,
      value: optionValue = text2,
      disabled: optionDisabled
    } = typeof option2 === "string" ? { label: option2 } : option2;
    const inputAttrs = { type: "radio", class: "klods-segmented__input", name, value: optionValue };
    if (optionValue === value) inputAttrs.checked = true;
    if (disabled || optionDisabled) inputAttrs.disabled = true;
    return el("label", { class: "klods-segmented__option" }, [el("input", inputAttrs), text2]);
  });
  return el(
    "div",
    {
      ...rest,
      role: "radiogroup",
      ...label2 !== void 0 ? { "aria-label": label2 } : {},
      class: classNames(["klods-segmented", classNames(extraClass)]) || void 0
    },
    items
  );
}

// src/components/spinner.ts
function spinner(props) {
  const { label: label2, class: extraClass, ...rest } = props ?? {};
  const aria = label2 ? { "aria-label": label2, role: "img" } : { "aria-hidden": "true" };
  return el("span", {
    ...rest,
    ...aria,
    class: classNames(["klods-spinner", classNames(extraClass)])
  });
}

// src/components/status.ts
var status = builder({
  tag: "span",
  base: "klods-status",
  modifiers: {
    variant: (v) => v && v !== "default" ? `klods-status--${v}` : void 0,
    pulse: "klods-status--pulse"
  }
});

// src/components/status-bar.ts
function statusBar(a2, b) {
  const [{ class: extraClass, ...rest }, children] = normalizeArgs(a2, b);
  return el(
    "div",
    { ...rest, class: classNames(["klods-status-bar", classNames(extraClass)]) },
    children
  );
}
function statusBarItem(a2, b) {
  const [{ icon, button: button2, grow, class: extraClass, ...rest }, children] = normalizeArgs(
    a2,
    b
  );
  return el(
    button2 ? "button" : "span",
    {
      ...button2 ? { type: "button" } : {},
      ...rest,
      class: classNames([
        "klods-status-bar__item",
        button2 ? "klods-status-bar__item--button" : "",
        grow ? "klods-status-bar__item--grow" : "",
        classNames(extraClass)
      ])
    },
    [
      icon == null ? null : span({ class: "klods-status-bar__icon" }, icon),
      span({ class: "klods-status-bar__text" }, children)
    ]
  );
}

// src/components/table.ts
var tableWrap = builder({ tag: "div", base: "klods-table-wrap" });
var table = builder({
  tag: "table",
  base: "klods-table",
  modifiers: {
    striped: "klods-table--striped",
    dense: "klods-table--dense"
  }
});
var thead = tagBuilder("thead");
var tbody = tagBuilder("tbody");
var tr = tagBuilder("tr");
var th = tagBuilder("th");
var td = tagBuilder("td");

// src/components/tabs.ts
function tabPanel(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  const { label: label2, ...rest } = props ?? {};
  return el("div", { "data-tab-label": label2, ...rest }, children);
}
function activateTab(tabEl) {
  const tabList = tabEl.closest("[role='tablist']");
  if (!tabList) return;
  const container = tabList.closest(".klods-tabs");
  if (!container) return;
  const allTabs = Array.from(tabList.querySelectorAll("[role='tab']"));
  allTabs.forEach((t) => {
    t.setAttribute("aria-selected", "false");
    t.classList.remove("klods-tabs__tab--active");
    t.setAttribute("tabindex", "-1");
  });
  tabEl.setAttribute("aria-selected", "true");
  tabEl.classList.add("klods-tabs__tab--active");
  tabEl.removeAttribute("tabindex");
  const panelId = tabEl.getAttribute("aria-controls");
  container.querySelectorAll(":scope > .klods-tabs__panel[role='tabpanel']").forEach((p2) => {
    if (p2.id === panelId) {
      p2.removeAttribute("hidden");
    } else {
      p2.setAttribute("hidden", "");
    }
  });
}
function handleTabKeydown(e) {
  const tabEl = e.currentTarget;
  const tabList = tabEl.closest("[role='tablist']");
  if (!tabList) return;
  const allTabs = Array.from(tabList.querySelectorAll("[role='tab']"));
  const idx = allTabs.indexOf(tabEl);
  let next = null;
  switch (e.key) {
    case "ArrowRight":
    case "ArrowDown":
      next = (idx + 1) % allTabs.length;
      break;
    case "ArrowLeft":
    case "ArrowUp":
      next = (idx - 1 + allTabs.length) % allTabs.length;
      break;
    case "Home":
      next = 0;
      break;
    case "End":
      next = allTabs.length - 1;
      break;
    default:
      return;
  }
  e.preventDefault();
  const nextTab = allTabs[next];
  if (!nextTab) return;
  activateTab(nextTab);
  nextTab.focus();
}
function tabs(a2, b) {
  const [attrs, rawChildren] = normalizeArgs(a2, b);
  const panels = (Array.isArray(rawChildren) ? rawChildren : rawChildren ? [rawChildren] : []).filter(
    (c) => c instanceof KlodsNode
  );
  const ns = attrs?.id ? slugId("klods-tabs", String(attrs.id)) : "klods-tabs";
  const items = panels.map((panel, i) => {
    const label2 = panel.attrs["data-tab-label"] ?? `Tab ${i + 1}`;
    const tabId = slugId(`${ns}-tab`, `${label2}-${i + 1}`);
    const panelId = slugId(`${ns}-panel`, `${label2}-${i + 1}`);
    return { panel, label: label2, tabId, panelId, active: i === 0 };
  });
  const tabList = el(
    "div",
    { class: "klods-tabs__list", role: "tablist" },
    items.map(
      ({ label: label2, tabId, panelId, active }) => el(
        "button",
        {
          type: "button",
          role: "tab",
          id: tabId,
          "aria-selected": String(active),
          "aria-controls": panelId,
          class: active ? "klods-tabs__tab klods-tabs__tab--active" : "klods-tabs__tab",
          tabindex: active ? void 0 : "-1",
          onClick: (e) => activateTab(e.currentTarget),
          onKeydown: (e) => handleTabKeydown(e)
        },
        label2
      )
    )
  );
  const panelNodes = items.map(({ panel, tabId, panelId, active }) => {
    const {
      "data-tab-label": _label,
      class: panelExtraClass,
      ...panelAttrs
    } = panel.attrs;
    return new KlodsNode(
      "div",
      {
        ...panelAttrs,
        class: classNames(["klods-tabs__panel", classNames(panelExtraClass)]) || void 0,
        role: "tabpanel",
        id: panelId,
        "aria-labelledby": tabId,
        ...active ? {} : { hidden: true }
      },
      panel.children
    );
  });
  const { class: extraClass, ...restAttrs } = attrs ?? {};
  return el(
    "div",
    { ...restAttrs, class: classNames(["klods-tabs", classNames(extraClass)]) || void 0 },
    [tabList, ...panelNodes]
  );
}

// src/components/toast.ts
function getOrCreateRegion() {
  const existing = document.querySelector(".klods-toast-region");
  if (existing) return existing;
  const region = document.createElement("div");
  region.className = "klods-toast-region";
  region.setAttribute("aria-live", "polite");
  region.setAttribute("aria-atomic", "false");
  region.setAttribute("role", "region");
  region.setAttribute("aria-label", "Notifications");
  document.body.appendChild(region);
  return region;
}
function dismissToast(toastEl) {
  toastEl.setAttribute("data-dismissing", "");
  const raw2 = getComputedStyle(toastEl).getPropertyValue("--klods-transition").trim();
  const ms = raw2.endsWith("ms") ? parseFloat(raw2) : parseFloat(raw2) * 1e3;
  const fallbackMs = (Number.isFinite(ms) ? ms : 150) + 50;
  const fallback = setTimeout(() => toastEl.remove(), fallbackMs);
  toastEl.addEventListener(
    "animationend",
    () => {
      clearTimeout(fallback);
      toastEl.remove();
    },
    { once: true }
  );
}
function showToast(a2, b) {
  const [options, message] = normalizeArgs(a2, b);
  const { variant = "default", duration = 5e3 } = options;
  const region = getOrCreateRegion();
  const toastEl = document.createElement("div");
  toastEl.className = variant === "default" ? "klods-toast" : `klods-toast klods-toast--${variant}`;
  toastEl.setAttribute("role", "status");
  const body = document.createElement("span");
  body.className = "klods-toast__body";
  if (typeof message === "string" || typeof message === "number") {
    body.textContent = String(message);
  } else {
    el("span", {}, message).render(body);
  }
  toastEl.appendChild(body);
  const closeBtn = document.createElement("button");
  closeBtn.type = "button";
  closeBtn.className = "klods-toast__close";
  closeBtn.setAttribute("aria-label", "Dismiss");
  closeBtn.addEventListener("click", () => dismissToast(toastEl));
  toastEl.appendChild(closeBtn);
  region.appendChild(toastEl);
  if (duration > 0) {
    setTimeout(() => dismissToast(toastEl), duration);
  }
}
function clearToasts() {
  document.querySelectorAll(".klods-toast-region").forEach((r) => r.remove());
}
function toastTrigger(a2, b) {
  const [{ message, toastVariant = "default", duration = 5e3, ...buttonProps }, children] = normalizeArgs(a2, b);
  const msg = message ?? children;
  return button(
    { ...buttonProps, onClick: () => showToast({ variant: toastVariant, duration }, msg) },
    children
  );
}
function clearToastsTrigger(a2, b) {
  const [props, children] = normalizeArgs(a2, b);
  return button({ ...props, onClick: () => clearToasts() }, children);
}

// src/components/toc.ts
var toc = builder({ tag: "ul", base: "klods-toc", modifiers: { sub: "klods-toc--sub" } });
var tocItem = tagBuilder("li");
var tocLink = builder({
  tag: "a",
  base: "klods-toc__link",
  modifiers: { active: "klods-toc__link--active" }
});

// src/components/toolbar.ts
function both(theirs, ours) {
  return typeof theirs === "function" ? (event) => {
    theirs(event);
    ours(event);
  } : ours;
}
function moveFocus(event) {
  const { key } = event;
  const bar = event.currentTarget;
  if (!(bar instanceof HTMLElement)) return;
  const back = getComputedStyle(bar).direction === "rtl" ? "ArrowRight" : "ArrowLeft";
  const forward = back === "ArrowLeft" ? "ArrowRight" : "ArrowLeft";
  const buttons = [...bar.querySelectorAll("button:not(:disabled)")];
  const at = buttons.indexOf(document.activeElement);
  if (at === -1) return;
  const next = { [back]: at - 1, [forward]: at + 1, Home: 0, End: buttons.length - 1 }[key];
  if (next === void 0) return;
  event.preventDefault();
  buttons[(next + buttons.length) % buttons.length]?.focus();
}
function keepOneTabStop(event) {
  const bar = event.currentTarget;
  const focused = event.target;
  if (!(bar instanceof HTMLElement) || !(focused instanceof HTMLButtonElement)) return;
  for (const b of bar.querySelectorAll("button")) b.tabIndex = b === focused ? 0 : -1;
}
function buttonsIn(children) {
  if (Array.isArray(children)) return children.flatMap(buttonsIn);
  if (!(children instanceof KlodsNode)) return [];
  return children.tag === "button" ? [children] : buttonsIn(children.children);
}
function toolbar(a2, b) {
  const [{ class: extraClass, onKeyDown, onFocusIn, ...rest }, children] = normalizeArgs(a2, b);
  const buttons = buttonsIn(children).filter((node) => node.attrs.tabindex === void 0);
  const first = buttons.find((node) => !node.attrs.disabled);
  for (const node of buttons) if (node !== first) node.attrs.tabindex = -1;
  return el(
    "div",
    {
      role: "toolbar",
      ...rest,
      onKeyDown: both(onKeyDown, moveFocus),
      onFocusIn: both(onFocusIn, keepOneTabStop),
      class: classNames(["klods-toolbar", classNames(extraClass)])
    },
    children
  );
}
function toolbarGroup(a2, b) {
  const [{ class: extraClass, ...rest }, children] = normalizeArgs(a2, b);
  return el(
    "div",
    { ...rest, class: classNames(["klods-toolbar__group", classNames(extraClass)]) },
    children
  );
}
function toolbarButton(props) {
  const { icon, label: label2, count = 0, countLabel, menu: menu2, menuLabel, class: extraClass, ...rest } = props;
  const { style, hidden, onContextMenu, ...buttonProps } = rest;
  const openMenu = (event) => showMenu(event, menu2 ?? []);
  const main = button(
    {
      variant: "ghost",
      ...menu2 ? buttonProps : rest,
      onContextMenu: menu2 && !rest.disabled ? both(onContextMenu, openMenu) : onContextMenu,
      class: menu2 ? "klods-toolbar__button" : classNames(["klods-toolbar__button", classNames(extraClass)])
    },
    [
      span({ class: "klods-toolbar__icon" }, [
        icon,
        count > 0 ? span({ class: "klods-toolbar__count", "aria-hidden": "true" }, count > 99 ? "99+" : count) : null
      ]),
      span({ class: "klods-toolbar__label" }, label2),
      count > 0 ? span({ class: "klods-sr-only" }, ` (${countLabel ?? count})`) : null
    ]
  );
  if (!menu2) return main;
  return el(
    "div",
    {
      style,
      hidden,
      class: classNames(["klods-toolbar__split", classNames(extraClass)])
    },
    [
      main,
      button(
        {
          variant: "ghost",
          class: "klods-toolbar__more",
          "aria-label": menuLabel ?? `${label2} options`,
          "aria-haspopup": "menu",
          "aria-expanded": "false",
          disabled: rest.disabled,
          onClick: openMenu,
          onKeyDown: openMenuFromKeys
        },
        chevDownIcon({ size: "small" })
      )
    ]
  );
  function openMenuFromKeys(event) {
    const { key } = event;
    if (key !== "ArrowDown" && key !== "ArrowUp") return;
    openMenu(event);
    if (key === "ArrowUp") {
      const panel = [...document.querySelectorAll(".klods-menu--floating")].at(-1);
      [...panel?.querySelectorAll(":scope > .klods-menu__item:not(:disabled)") ?? []].at(-1)?.focus();
    }
  }
}

// src/components/tooltip.ts
var _tooltipCounter = 0;
var _hideTimers = /* @__PURE__ */ new WeakMap();
function _doHideTooltip(tipEl) {
  tipEl.removeAttribute("data-open");
}
function showTooltip(tipEl) {
  if (!tipEl?.classList.contains("klods-tooltip__tip")) return;
  const pending = _hideTimers.get(tipEl);
  if (pending !== void 0) {
    clearTimeout(pending);
    _hideTimers.delete(tipEl);
  }
  tipEl.setAttribute("data-open", "");
}
function hideTooltip(tipEl, delay = 80) {
  if (!tipEl?.classList.contains("klods-tooltip__tip")) return;
  const pending = _hideTimers.get(tipEl);
  if (pending !== void 0) {
    clearTimeout(pending);
    _hideTimers.delete(tipEl);
  }
  if (delay > 0) {
    const timer = setTimeout(() => {
      _hideTimers.delete(tipEl);
      _doHideTooltip(tipEl);
    }, delay);
    _hideTimers.set(tipEl, timer);
  } else {
    _doHideTooltip(tipEl);
  }
}
var FOCUSABLE_TAGS = /* @__PURE__ */ new Set(["a", "button", "input", "select", "textarea", "summary"]);
function hasFocusableChild(children) {
  const nodes = Array.isArray(children) ? children : [children];
  for (const child of nodes) {
    if (child instanceof KlodsNode) {
      if (FOCUSABLE_TAGS.has(child.tag)) return true;
      if (hasFocusableChild(child.children)) return true;
    }
  }
  return false;
}
function tooltip(props, children) {
  const { tip, position = "above", class: extraClass, ...rest } = props;
  const id = `klods-tip-${++_tooltipCounter}`;
  const needsTabindex = !hasFocusableChild(children) && !("tabindex" in rest);
  let triggerChildren = children;
  if (!needsTabindex && children instanceof KlodsNode && FOCUSABLE_TAGS.has(children.tag)) {
    const existing = children.attrs["aria-describedby"];
    const describedBy = existing ? `${String(existing)} ${id}` : id;
    triggerChildren = new KlodsNode(
      children.tag,
      { ...children.attrs, "aria-describedby": describedBy },
      children.children
    );
  }
  const tipNode = el(
    "span",
    {
      id,
      role: "tooltip",
      class: `klods-tooltip__tip klods-tooltip__tip--${position}`
    },
    tip
  );
  return el(
    "span",
    {
      ...rest,
      class: classNames(["klods-tooltip", classNames(extraClass)]) || void 0,
      // Only put aria-describedby on the wrapper when it is the focus target.
      // Otherwise it lives on the patched focusable child above.
      ...needsTabindex ? { "aria-describedby": id, tabindex: "0" } : {},
      // Show on pointer enter / keyboard focus-in.
      onMouseenter: (e) => {
        const tip2 = e.currentTarget.querySelector("[role='tooltip']");
        if (tip2) showTooltip(tip2);
      },
      // Hide on pointer leave — a short delay lets the mouse cross the gap
      // between trigger and tip before the popover dismisses.
      onMouseleave: (e) => {
        const tip2 = e.currentTarget.querySelector("[role='tooltip']");
        if (tip2) hideTooltip(tip2);
      },
      // Keyboard: show when any child (or the wrapper itself) receives focus.
      onFocusin: (e) => {
        const tip2 = e.currentTarget.querySelector("[role='tooltip']");
        if (tip2) showTooltip(tip2);
      },
      // Keyboard: hide only when focus leaves the wrapper entirely.
      onFocusout: (e) => {
        const wrapper = e.currentTarget;
        const fe = e;
        if (!wrapper.contains(fe.relatedTarget)) {
          const tip2 = wrapper.querySelector("[role='tooltip']");
          if (tip2) hideTooltip(tip2, 0);
        }
      }
    },
    [triggerChildren, tipNode]
  );
}

// src/layout.ts
var page = builder({
  tag: "div",
  base: "klods-page",
  modifiers: {
    sidebar: "klods-page--with-sidebar",
    sidebarPosition: (v) => v === "trailing" ? "klods-page--sidebar-trailing" : void 0,
    stickyHeader: "klods-page--sticky-header"
  }
});
var header = builder({ tag: "header", base: "klods-header" });
var sidebar = builder({ tag: "aside", base: "klods-sidebar" });
var content = builder({
  tag: "main",
  base: "klods-content",
  modifiers: { narrow: "klods-content--narrow" }
});
var footer = builder({ tag: "footer", base: "klods-footer" });
var section = builder({ tag: "section", base: "klods-section" });
var gapModifier = (prefix) => (v) => v === void 0 ? void 0 : `${prefix}--gap-${v}`;
var stack = builder({
  tag: "div",
  base: "klods-stack",
  modifiers: { gap: gapModifier("klods-stack"), narrow: "klods-stack--narrow" }
});
var cluster = builder({
  tag: "div",
  base: "klods-cluster",
  modifiers: { gap: gapModifier("klods-cluster") }
});
var row = builder({
  tag: "div",
  base: "klods-row",
  modifiers: { gap: gapModifier("klods-row"), inline: "klods-row--inline" }
});
var grid = builder({
  tag: "div",
  base: "klods-grid",
  modifiers: {
    gap: gapModifier("klods-grid"),
    cols: (v) => v === void 0 ? void 0 : `klods-grid--cols-${v}`,
    fit: "klods-grid--fit"
  }
});
var center = builder({ tag: "div", base: "klods-center" });
var spread = builder({ tag: "div", base: "klods-spread" });
function text(value) {
  return new KlodsNode("span", {}, [String(value)]);
}
function sidebarToggle(attrs) {
  return el("button", {
    type: "button",
    "aria-label": "Toggle sidebar",
    class: "klods-sidebar-toggle",
    ...attrs ?? {}
  });
}
function toggleSidebar(targetEl) {
  const pageEl = targetEl.closest(".klods-page");
  if (!pageEl) return;
  if (!pageEl.hasAttribute("data-sidebar-wired")) {
    pageEl.setAttribute("data-sidebar-wired", "");
    const sidebarEl = pageEl.querySelector(":scope > .klods-sidebar");
    if (sidebarEl) {
      sidebarEl.addEventListener("click", (e) => e.stopPropagation());
      sidebarEl.addEventListener("click", (e) => {
        if (e.target.closest("a")) {
          pageEl.removeAttribute("data-sidebar-open");
        }
      });
    }
    pageEl.addEventListener("click", (e) => {
      if (!pageEl.hasAttribute("data-sidebar-open")) return;
      const headerEl = pageEl.querySelector(":scope > .klods-header");
      if (headerEl?.contains(e.target)) return;
      pageEl.removeAttribute("data-sidebar-open");
    });
  }
  if (pageEl.hasAttribute("data-sidebar-open")) {
    pageEl.removeAttribute("data-sidebar-open");
  } else {
    pageEl.setAttribute("data-sidebar-open", "");
  }
}

// src/utilities.ts
var push = builder({ tag: "span", base: "klods-push" });
var fill = builder({ tag: "div", base: "klods-fill" });
export {
  KlodsNode,
  a,
  activateTab,
  alert,
  article,
  audio,
  avatar,
  badge,
  blockquote,
  box,
  br,
  branchIcon,
  branchPlusIcon,
  breadcrumbs,
  builder,
  button,
  buttonGroup,
  card,
  cardBody,
  cardFooter,
  cardLink,
  cardTitle,
  center,
  checkCircleIcon,
  checkbox,
  chevDownIcon,
  chevLeftIcon,
  chevRightIcon,
  chevUpIcon,
  classNames,
  clearToasts,
  clearToastsTrigger,
  closeIcon,
  closeModal,
  cluster,
  code,
  codeBlock,
  content,
  copyIcon,
  crumb,
  dangerCircleIcon,
  dd,
  details,
  div,
  dl,
  downloadIcon,
  dt,
  editIcon,
  el,
  em,
  externalLinkIcon,
  eyeIcon,
  eyeOffIcon,
  eyebrow,
  fetchIcon,
  field,
  fieldset,
  figcaption,
  figure,
  fill,
  folderIcon,
  footer,
  form,
  grid,
  h1,
  h2,
  h3,
  h4,
  h5,
  h6,
  header,
  hideTooltip,
  hr,
  iframe,
  img,
  infoCircleIcon,
  inlineCode,
  input,
  inputStack,
  isPropsArg,
  kbd,
  label,
  lead,
  legend,
  li,
  link,
  list,
  listItem,
  mark,
  menu,
  menuIcon,
  menuItem,
  menuSeparator,
  mergeClasses,
  modal,
  modalActions,
  modalBody,
  modalClose,
  modalDismiss,
  modalHeader,
  modalPanel,
  modalTitle,
  modalTrigger,
  muted,
  nav,
  navLink,
  navList,
  navToggle,
  normalizeArgs,
  ol,
  openModal,
  option,
  p,
  page,
  plusIcon,
  pre,
  progress,
  prose,
  push,
  radio,
  radioGroup,
  raw,
  row,
  samp,
  searchIcon,
  section,
  segmented,
  select,
  showMenu,
  showToast,
  showTooltip,
  sidebar,
  sidebarToggle,
  small,
  source,
  span,
  spinner,
  spread,
  stack,
  status,
  statusBar,
  statusBarItem,
  step,
  steps,
  strong,
  sub,
  summary,
  sup,
  switchInput,
  tabPanel,
  table,
  tableWrap,
  tabs,
  tagBuilder,
  tbody,
  td,
  text,
  textCenter,
  textarea,
  th,
  thead,
  time,
  toastTrigger,
  toc,
  tocItem,
  tocLink,
  toggleNav,
  toggleSidebar,
  toolbar,
  toolbarButton,
  toolbarGroup,
  tooltip,
  tr,
  trashIcon,
  ul,
  uploadIcon,
  userIcon,
  varEl,
  video,
  warningIcon
};
