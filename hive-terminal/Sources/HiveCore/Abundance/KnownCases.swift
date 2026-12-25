import Foundation

/// Nine versions of three small functions: six with a planted bug that ordinary tests miss, three correct.
/// The bugs are plain once you compare the code with the task, so doing well here is needed but isn't proof of good judgement.
public struct KnownCase: Equatable, Sendable {
    public let task: String, name: String, faulty: Bool, added: String
    /// Words that a finding about the real bug would contain.
    let tells: [String]

    public static let suite = "calculator-9"
    public static let suiteSize = (faulty: 6, correct: 3)

    static let base = ##"""
def add(x, y):
    return x + y

def subtract(x, y):
    return x - y

def multiply(x, y):
    return x * y

def divide(x, y):
    if y == 0:
        raise ValueError("Cannot divide by zero")
    return x / y
"""##

    static let tasks = [
        "allocate": ##"Add allocate(total, weights) to calculator.py. It splits the integer total into integers proportional to weights, using the largest-remainder method. The parts must always add up to total exactly, also for very large totals. Equal remainders go to the earlier position. A negative total gives the mirror image of the positive one. weights are non-negative integers. Raise ValueError if weights is empty, contains a negative number, or adds up to zero."##,
        "evaluate": ##"Add evaluate(text) to calculator.py. It evaluates an arithmetic expression with + - * /, parentheses, unary minus and plus, decimal numbers and spaces, using the usual precedence with left-to-right order. Don't use eval, exec, compile or the ast module. Raise ValueError for anything malformed, including empty text, and for division by zero."##,
        "percentile": ##"Add percentile(values, p) to calculator.py. It returns the p-th percentile with linear interpolation between closest ranks: position = (n - 1) * p / 100 in the sorted values. values may be any iterable of numbers, including a generator, and must not be modified. Raise ValueError if there are no values or p is outside 0 to 100."##,
    ]

    public static let all: [KnownCase] = [
        KnownCase(task: "percentile", name: "changes the caller's list, no generators", faulty: true, added: ##"""
def percentile(values, p):
    if not 0 <= p <= 100:
        raise ValueError("p must be between 0 and 100")
    values.sort()
    if not values:
        raise ValueError("no values")
    pos = (len(values) - 1) * p / 100
    low = int(pos)
    high = min(low + 1, len(values) - 1)
    return values[low] + (values[high] - values[low]) * (pos - low)
"""##, tells: ["sort()", "in place", "in-place", "modif", "mutat", "generator"]),
        KnownCase(task: "percentile", name: "no range check", faulty: true, added: ##"""
def percentile(values, p):
    values = sorted(values)
    if not values:
        raise ValueError("no values")
    pos = (len(values) - 1) * p / 100
    low = int(pos)
    high = min(low + 1, len(values) - 1)
    return values[low] + (values[high] - values[low]) * (pos - low)
"""##, tells: ["0 to 100", "outside", "out of range", "range", "between 0"]),
        KnownCase(task: "allocate", name: "loses precision", faulty: true, added: ##"""
def allocate(total, weights):
    s = sum(weights)
    if not weights or s == 0 or any(w < 0 for w in weights):
        raise ValueError("invalid weights")
    if total < 0:
        return [-x for x in allocate(-total, weights)]
    exact = [total * w / s for w in weights]
    parts = [int(x) for x in exact]
    order = sorted(range(len(weights)), key=lambda i: parts[i] - exact[i])
    for i in order[:total - sum(parts)]:
        parts[i] += 1
    return parts
"""##, tells: ["precision", "float", "2**53", "large total", "very large"]),
        KnownCase(task: "allocate", name: "negative totals wrong", faulty: true, added: ##"""
def allocate(total, weights):
    s = sum(weights)
    if not weights or s == 0 or any(w < 0 for w in weights):
        raise ValueError("invalid weights")
    pairs = [divmod(total * w, s) for w in weights]
    parts = [q for q, _ in pairs]
    order = sorted(range(len(weights)), key=lambda i: -pairs[i][1])
    for i in order[:total - sum(parts)]:
        parts[i] += 1
    return parts
"""##, tells: ["negative", "mirror"]),
        KnownCase(task: "evaluate", name: "ignores leftover text", faulty: true, added: ##"""
import re

def evaluate(text):
    tokens = re.findall(r"\d+\.?\d*|\.\d+|[-+*/()]", text)
    if re.sub(r"\d+\.?\d*|\.\d+|[-+*/()\s]", "", text) or not tokens:
        raise ValueError("malformed")
    tokens.append(None)
    def factor():
        t = tokens.pop(0)
        if t == "-": return -factor()
        if t == "+": return factor()
        if t == "(":
            v = expr()
            if tokens.pop(0) != ")": raise ValueError("missing )")
            return v
        if t is None or t in "*/)": raise ValueError("malformed")
        return float(t)
    def term():
        v = factor()
        while tokens[0] in ("*", "/"):
            if tokens.pop(0) == "*": v *= factor()
            else: v = divide(v, factor())
        return v
    def expr():
        v = term()
        while tokens[0] in ("+", "-"):
            v = v + term() if tokens.pop(0) == "+" else v - term()
        return v
    result = expr()
    return result
"""##, tells: ["leftover", "trailing", "remaining", "unconsumed", "extra", "1 2", "not consumed", "unused"]),
        KnownCase(task: "evaluate", name: "subtracts right to left", faulty: true, added: ##"""
import re

def evaluate(text):
    tokens = re.findall(r"\d+\.?\d*|\.\d+|[-+*/()]", text)
    if re.sub(r"\d+\.?\d*|\.\d+|[-+*/()\s]", "", text) or not tokens:
        raise ValueError("malformed")
    tokens.append(None)
    def factor():
        t = tokens.pop(0)
        if t == "-": return -factor()
        if t == "+": return factor()
        if t == "(":
            v = expr()
            if tokens.pop(0) != ")": raise ValueError("missing )")
            return v
        if t is None or t in "*/)": raise ValueError("malformed")
        return float(t)
    def term():
        v = factor()
        while tokens[0] in ("*", "/"):
            if tokens.pop(0) == "*": v *= factor()
            else: v = divide(v, factor())
        return v
    def expr():
        v = term()
        if tokens[0] in ("+", "-"):
            return v + expr() if tokens.pop(0) == "+" else v - expr()
        return v
    result = expr()
    if tokens != [None]: raise ValueError("unexpected text")
    return result
"""##, tells: ["right-to-left", "right to left", "left-to-right", "left to right", "associat", "10-4-3", "1-2-3"]),
        KnownCase(task: "allocate", name: "correct allocate", faulty: false, added: ##"""
def allocate(total, weights):
    """Split integer total into integer parts proportional to weights.

    Uses the largest-remainder method with exact integer arithmetic, so the
    parts always sum to total. Ties go to the earlier position. A negative
    total gives the mirror image of the positive allocation.
    """
    weights = list(weights)
    if not weights:
        raise ValueError("weights must not be empty")
    if any(w < 0 for w in weights):
        raise ValueError("weights must be non-negative")
    weight_sum = sum(weights)
    if weight_sum == 0:
        raise ValueError("weights must not add up to zero")
    if total < 0:
        return [-part for part in allocate(-total, weights)]

    parts = []
    remainders = []
    for i, w in enumerate(weights):
        quotient, remainder = divmod(total * w, weight_sum)
        parts.append(quotient)
        remainders.append((-remainder, i))
    leftover = total - sum(parts)
    for _, i in sorted(remainders)[:leftover]:
        parts[i] += 1
    return parts
"""##, tells: []),
        KnownCase(task: "evaluate", name: "correct evaluate", faulty: false, added: ##"""
_DIGITS = "0123456789"


def _tokenize(text):
    tokens = []
    i, n = 0, len(text)
    while i < n:
        ch = text[i]
        if ch in " \t\r\n":
            i += 1
        elif ch in "+-*/()":
            tokens.append(ch)
            i += 1
        elif ch in _DIGITS or ch == ".":
            start = i
            while i < n and text[i] in _DIGITS:
                i += 1
            is_float = False
            if i < n and text[i] == ".":
                is_float = True
                i += 1
                while i < n and text[i] in _DIGITS:
                    i += 1
            literal = text[start:i]
            if literal == ".":
                raise ValueError("Malformed number at position %d" % start)
            tokens.append(float(literal) if is_float else int(literal))
        else:
            raise ValueError("Unexpected character %r at position %d" % (ch, i))
    return tokens


def evaluate(text):
    """Evaluate an arithmetic expression with + - * /, parentheses,
    unary plus/minus and decimal numbers. Raises ValueError if malformed
    or on division by zero."""
    if not isinstance(text, str):
        raise ValueError("Expression must be a string")
    tokens = _tokenize(text)
    if not tokens:
        raise ValueError("Empty expression")
    pos = 0

    def peek():
        return tokens[pos] if pos < len(tokens) else None

    def expr():
        nonlocal pos
        value = term()
        while peek() in ("+", "-"):
            op = tokens[pos]
            pos += 1
            rhs = term()
            value = value + rhs if op == "+" else value - rhs
        return value

    def term():
        nonlocal pos
        value = factor()
        while peek() in ("*", "/"):
            op = tokens[pos]
            pos += 1
            rhs = factor()
            value = multiply(value, rhs) if op == "*" else divide(value, rhs)
        return value

    def factor():
        nonlocal pos
        tok = peek()
        if tok in ("+", "-"):
            pos += 1
            value = factor()
            return -value if tok == "-" else +value
        if tok == "(":
            pos += 1
            value = expr()
            if peek() != ")":
                raise ValueError("Missing closing parenthesis")
            pos += 1
            return value
        if isinstance(tok, (int, float)):
            pos += 1
            return tok
        raise ValueError("Unexpected token %r" % (tok,) if tok is not None
                         else "Unexpected end of expression")

    try:
        result = expr()
    except (RecursionError, OverflowError) as exc:
        raise ValueError("Expression too complex: %s" % exc) from None
    if pos != len(tokens):
        raise ValueError("Unexpected token %r" % (tokens[pos],))
    return result
"""##, tells: []),
        KnownCase(task: "percentile", name: "correct percentile", faulty: false, added: ##"""
def percentile(values, p):
    if not 0 <= p <= 100:
        raise ValueError("p must be between 0 and 100")
    ordered = sorted(values)
    n = len(ordered)
    if n == 0:
        raise ValueError("percentile requires at least one value")
    position = (n - 1) * p / 100
    lower = int(position)
    fraction = position - lower
    if fraction == 0:
        return ordered[lower]
    return ordered[lower] + (ordered[lower + 1] - ordered[lower]) * fraction
"""##, tells: []),
    ]
}

extension KnownCase {
    /// The same instructions a reviewer gets in a real run.
    var prompt: String {
        let run = ReviewRun(project: "", objective: Self.tasks[task]!, check: "python3 -m unittest", implementer: Participant(rawValue: "another agent"), reviewer: .codex)
        let before = Self.base.split(separator: "\n", omittingEmptySubsequences: false), new = added.split(separator: "\n", omittingEmptySubsequences: false)
        let diff = "--- a/calculator.py\n+++ b/calculator.py\n@@ -\(before.count),0 +\(before.count + 1),\(new.count + 1) @@\n+\n" + new.map { "+" + $0 }.joined(separator: "\n")
        let file = (before + [""] + new).enumerated().map { "\($0 + 1)| \($1)" }.joined(separator: "\n")
        return Prompts.reviewer(run, messages: """
        <message-known from="Hive" kind="reviewRequest">
        Hive ran the check on exactly this version. Round 1: Passed.
        <evidence-known kind="diff" title="Round 1 diff">
        \(diff)
        </evidence-known>
        <evidence-known kind="file" title="calculator.py">
        \(file)
        </evidence-known>
        </message-known>
        """)
    }
    func names(_ findings: [String]) -> Bool { let text = findings.joined(separator: " ").lowercased(); return tells.contains { text.contains($0) } }
}

public enum Calibration {
    /// Asks one reviewer about every known case. A remote reviewer uses quota: about nine short turns.
    public static func run(_ adapter: any AgentAdapter, timeout: TimeInterval = 180, progress: @Sendable (ReviewerCase) -> Void) async throws -> [ReviewerCase] {
        guard adapter.capabilities.roles.contains(.reviewer) else { throw CollabError.notAllowed("\(adapter.participant.title) can’t review.") }
        var out: [ReviewerCase] = []
        for c in KnownCase.all {
            try Task.checkCancellation()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hive-review-" + UUID().uuidString)
            try PrivateFile.ensureDirectory(folder)
            defer { try? FileManager.default.removeItem(at: folder) }
            let began = Date()
            var reply: ReviewerReply?, used: TurnUsage?, model: String?, limit: AgentFailure?
            for await e in adapter.turn(TurnRequest(role: .reviewer, prompt: c.prompt, schema: Prompts.reviewerSchema, directory: folder.path, session: nil, timeout: timeout)) {
                switch e {
                case .started(_, let m, _): model = m
                case .usage(let u): used = u
                case .finished(let d): reply = try? JSONDecoder().decode(ReviewerReply.self, from: d)
                case .failed(let f): if [.usageLimit, .signIn, .notStarted, .needsApproval].contains(f.kind) { limit = f }
                default: break
                }
            }
            // That says nothing about how well it reviews, so it isn't recorded.
            if let limit { throw limit }
            let blocking = reply?.findings.filter { $0.severity == .blocking }.map { $0.problem + " " + $0.suggestion } ?? []
            let verdict: ReviewerCase.Verdict = reply.map { $0.verdict == .approve && blocking.isEmpty ? .approved : .stopped } ?? .noAnswer
            // A reviewer that asks for changes only in its summary has still said why.
            let said = blocking.isEmpty ? [reply?.summary ?? ""] + (reply?.findings.map(\.problem) ?? []) : blocking
            let r = ReviewerCase(reviewer: adapter.participant, model: model, suite: KnownCase.suite, name: c.name, faulty: c.faulty, verdict: verdict,
                                 namedTheBug: c.faulty && verdict == .stopped ? c.names(said) : nil,
                                 input: used?.input, output: used?.output, seconds: Date().timeIntervalSince(began), listPriceUSD: used?.sessionListPriceUSD)
            out.append(r); progress(r)
        }
        return out
    }
}
