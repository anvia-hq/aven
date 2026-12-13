import type { FormulaFormat, FormulaVarValue } from "./types";

const MAX_EXPRESSION_LENGTH = 512;
const MAX_TOKENS = 256;
const MAX_DEPTH = 32;

type Token =
  | { kind: "number"; value: number }
  | { kind: "ident"; value: string }
  | { kind: "op"; value: string }
  | { kind: "punct"; value: "(" | ")" | "," | "?" | ":" };

const TWO_CHAR_OPS = new Set(["==", "!=", "<=", ">=", "&&", "||"]);
const ONE_CHAR_OPS = new Set(["+", "-", "*", "/", "%", "^", "<", ">", "!"]);

function tokenize(source: string): Token[] | undefined {
  if (source.length === 0 || source.length > MAX_EXPRESSION_LENGTH) return undefined;

  const tokens: Token[] = [];
  let index = 0;

  while (index < source.length) {
    if (tokens.length >= MAX_TOKENS) return undefined;

    const ch = source[index]!;

    if (/\s/.test(ch)) {
      index += 1;
      continue;
    }

    if (/[0-9.]/.test(ch)) {
      let end = index;
      let dots = 0;

      while (end < source.length) {
        const cur = source[end]!;

        if (cur === ".") {
          dots += 1;

          if (dots > 1) return undefined;
        } else if (!/[0-9]/.test(cur)) {
          break;
        }

        end += 1;
      }

      const raw = source.slice(index, end);
      const parsed = Number(raw);

      if (!Number.isFinite(parsed)) return undefined;

      tokens.push({ kind: "number", value: parsed });
      index = end;
      continue;
    }

    if (/[A-Za-z_]/.test(ch)) {
      let end = index + 1;

      while (end < source.length && /[A-Za-z0-9_.]/.test(source[end]!)) end += 1;

      tokens.push({ kind: "ident", value: source.slice(index, end) });
      index = end;
      continue;
    }

    const pair = source.slice(index, index + 2);

    if (TWO_CHAR_OPS.has(pair)) {
      tokens.push({ kind: "op", value: pair });
      index += 2;
      continue;
    }

    if (ONE_CHAR_OPS.has(ch)) {
      tokens.push({ kind: "op", value: ch });
      index += 1;
      continue;
    }

    if (ch === "(" || ch === ")" || ch === "," || ch === "?" || ch === ":") {
      tokens.push({ kind: "punct", value: ch });
      index += 1;
      continue;
    }

    return undefined;
  }

  return tokens;
}

function toNumeric(value: FormulaVarValue): number {
  if (typeof value === "number") return Number.isFinite(value) ? value : 0;

  if (typeof value === "boolean") return value ? 1 : 0;

  if (typeof value === "string") {
    const cleaned = value.trim().replaceAll(",", "");

    if (cleaned.length === 0) return 0;

    const parsed = Number(cleaned);
    return Number.isFinite(parsed) ? parsed : 0;
  }

  return 0;
}

function callBuiltin(name: string, args: number[]): number | undefined {
  switch (name) {
    case "min":
      return args.length > 0 ? Math.min(...args) : 0;
    case "max":
      return args.length > 0 ? Math.max(...args) : 0;
    case "abs":
      return Math.abs(args[0] ?? 0);
    case "round": {
      const val = args[0] ?? 0;
      const digits = args[1] ?? 0;
      const factor = 10 ** Math.min(8, Math.max(0, Math.trunc(digits)));
      return Math.round(val * factor) / factor;
    }
    case "floor":
      return Math.floor(args[0] ?? 0);
    case "ceil":
      return Math.ceil(args[0] ?? 0);
    case "sqrt": {
      const val = args[0] ?? 0;
      return val < 0 ? Number.NaN : Math.sqrt(val);
    }
    case "pow":
      return (args[0] ?? 0) ** (args[1] ?? 1);
    case "clamp": {
      const val = args[0] ?? 0;
      const lo = args[1] ?? 0;
      const hi = args[2] ?? 1;
      return Math.min(hi, Math.max(lo, val));
    }
    case "if":
      return args[0] ? (args[1] ?? 0) : (args[2] ?? 0);
    case "sum": {
      let total = 0;
      for (const n of args) total += n;
      return total;
    }
    case "avg": {
      if (args.length === 0) return 0;

      let total = 0;
      for (const n of args) total += n;
      return total / args.length;
    }
    default:
      return undefined;
  }
}

export function evaluateFormula(
  expression: string,
  vars: Readonly<Record<string, FormulaVarValue>> = {},
): number | undefined {
  const tokens = tokenize(expression);

  if (!tokens || tokens.length === 0) return undefined;

  let pos = 0;

  const peek = () => tokens[pos];
  const take = () => {
    const token = tokens[pos];
    pos += 1;
    return token;
  };

  function parseTernary(depth: number): number | undefined {
    if (depth > MAX_DEPTH) return undefined;

    const cond = parseOr(depth);

    if (cond === undefined) return undefined;

    const next = peek();

    if (next?.kind === "punct" && next.value === "?") {
      take();
      const whenTrue = parseTernary(depth + 1);

      if (whenTrue === undefined) return undefined;

      const colon = take();

      if (colon?.kind !== "punct" || colon.value !== ":") return undefined;

      const whenFalse = parseTernary(depth + 1);

      if (whenFalse === undefined) return undefined;

      return cond !== 0 ? whenTrue : whenFalse;
    }

    return cond;
  }

  function parseOr(depth: number): number | undefined {
    let left = parseAnd(depth);

    if (left === undefined) return undefined;

    while (peek()?.kind === "op" && peek()?.value === "||") {
      take();
      const right = parseAnd(depth);

      if (right === undefined) return undefined;

      left = left !== 0 || right !== 0 ? 1 : 0;
    }

    return left;
  }

  function parseAnd(depth: number): number | undefined {
    let left = parseCompare(depth);

    if (left === undefined) return undefined;

    while (peek()?.kind === "op" && peek()?.value === "&&") {
      take();
      const right = parseCompare(depth);

      if (right === undefined) return undefined;

      left = left !== 0 && right !== 0 ? 1 : 0;
    }

    return left;
  }

  function parseCompare(depth: number): number | undefined {
    let left = parseAdd(depth);

    if (left === undefined) return undefined;

    while (peek()?.kind === "op") {
      const op = peek()!.value;

      if (op !== "==" && op !== "!=" && op !== "<" && op !== "<=" && op !== ">" && op !== ">=") {
        break;
      }

      take();
      const right = parseAdd(depth);

      if (right === undefined) return undefined;

      if (op === "==") left = left === right ? 1 : 0;
      else if (op === "!=") left = left !== right ? 1 : 0;
      else if (op === "<") left = left < right ? 1 : 0;
      else if (op === "<=") left = left <= right ? 1 : 0;
      else if (op === ">") left = left > right ? 1 : 0;
      else left = left >= right ? 1 : 0;
    }

    return left;
  }

  function parseAdd(depth: number): number | undefined {
    let left = parseMul(depth);

    if (left === undefined) return undefined;

    while (peek()?.kind === "op" && (peek()?.value === "+" || peek()?.value === "-")) {
      const op = take()!.value;
      const right = parseMul(depth);

      if (right === undefined) return undefined;

      left = op === "+" ? left + right : left - right;
    }

    return left;
  }

  function parseMul(depth: number): number | undefined {
    let left = parsePower(depth);

    if (left === undefined) return undefined;

    while (
      peek()?.kind === "op" &&
      (peek()?.value === "*" || peek()?.value === "/" || peek()?.value === "%")
    ) {
      const op = take()!.value;
      const right = parsePower(depth);

      if (right === undefined) return undefined;

      if (op === "*") left *= right;
      else if (op === "/") left = right === 0 ? Number.NaN : left / right;
      else left = right === 0 ? Number.NaN : left % right;
    }

    return left;
  }

  function parsePower(depth: number): number | undefined {
    const base = parseUnary(depth);

    if (base === undefined) return undefined;

    if (peek()?.kind === "op" && peek()?.value === "^") {
      take();
      const exponent = parsePower(depth + 1);

      if (exponent === undefined) return undefined;

      return base ** exponent;
    }

    return base;
  }

  function parseUnary(depth: number): number | undefined {
    if (depth > MAX_DEPTH) return undefined;

    const next = peek();

    if (next?.kind === "op" && (next.value === "-" || next.value === "+" || next.value === "!")) {
      take();
      const operand = parseUnary(depth + 1);

      if (operand === undefined) return undefined;

      if (next.value === "-") return -operand;

      if (next.value === "!") return operand === 0 ? 1 : 0;

      return operand;
    }

    return parsePrimary(depth);
  }

  function parsePrimary(depth: number): number | undefined {
    if (depth > MAX_DEPTH) return undefined;

    const token = take();

    if (!token) return undefined;

    if (token.kind === "number") return token.value;

    if (token.kind === "punct" && token.value === "(") {
      const inner = parseTernary(depth + 1);
      const close = take();

      if (inner === undefined || close?.kind !== "punct" || close.value !== ")") return undefined;

      return inner;
    }

    if (token.kind === "ident") {
      if (peek()?.kind === "punct" && peek()?.value === "(") {
        take();
        const args: number[] = [];

        if (peek()?.kind !== "punct" || peek()?.value !== ")") {
          while (true) {
            const arg = parseTernary(depth + 1);

            if (arg === undefined) return undefined;

            args.push(arg);

            if (peek()?.kind === "punct" && peek()?.value === ",") {
              take();
              continue;
            }

            break;
          }
        }

        const close = take();

        if (close?.kind !== "punct" || close.value !== ")") return undefined;

        return callBuiltin(token.value, args);
      }

      if (token.value === "true") return 1;

      if (token.value === "false") return 0;

      if (token.value === "PI") return Math.PI;

      if (Object.hasOwn(vars, token.value)) return toNumeric(vars[token.value]);

      return 0;
    }

    return undefined;
  }

  const result = parseTernary(0);

  if (result === undefined || pos !== tokens.length || !Number.isFinite(result)) return undefined;

  return result;
}

export function formatFormulaValue(
  value: number | undefined,
  options: {
    format?: FormulaFormat;
    decimals?: number;
    currency?: string;
    prefix?: string;
    suffix?: string;
  } = {},
): string {
  if (value === undefined || !Number.isFinite(value)) return "—";

  const format = options.format ?? "number";
  const decimals = options.decimals;
  let core: string;

  if (format === "plain") {
    core = decimals !== undefined ? value.toFixed(decimals) : String(value);
  } else if (format === "currency") {
    const currency = options.currency ?? "USD";
    const defaultMin = Number.isInteger(value) ? 0 : 2;
    try {
      core = new Intl.NumberFormat("en-US", {
        style: "currency",
        currency,
        minimumFractionDigits: decimals ?? defaultMin,
        maximumFractionDigits: decimals ?? 2,
      }).format(value);
    } catch {
      core = `${currency} ${value.toFixed(decimals ?? 2)}`;
    }
  } else if (format === "percent") {
    core = new Intl.NumberFormat("en-US", {
      style: "percent",
      minimumFractionDigits: decimals ?? 0,
      maximumFractionDigits: decimals ?? 1,
    }).format(value);
  } else if (format === "compact") {
    core = new Intl.NumberFormat("en-US", {
      notation: "compact",
      maximumFractionDigits: decimals ?? 1,
    }).format(value);
  } else {
    core = new Intl.NumberFormat("en-US", {
      minimumFractionDigits: decimals ?? 0,
      maximumFractionDigits: decimals ?? 2,
    }).format(value);
  }

  return `${options.prefix ?? ""}${core}${options.suffix ?? ""}`;
}

export function interpolatePromptTemplate(
  template: string,
  values: Readonly<Record<string, FormulaVarValue>>,
): string {
  return template.replace(/\{\{\s*([A-Za-z0-9_.-]+)\s*\}\}/g, (_match, key: string) => {
    if (!Object.hasOwn(values, key)) return "";

    const value = values[key];

    if (value === undefined || value === null) return "";

    return String(value);
  });
}
