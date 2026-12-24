Module: lsp-dylan-impl
Synopsis: Support for LSP objects (Range, Position, etc) and anything
          else specific to the LSP protocol.


// --- DiagnosticSeverity ---

define constant $diagnostic-severity-error = 1;
define constant $diagnostic-severity-warning = 2;
//define constant $diagnostic-severity-information = 3;
//define constant $diagnostic-severity-hint = 4;


// --- CompletionItemKind ---

define constant $completion-item-kind-function = 3;
define constant $completion-item-kind-variable = 6;
define constant $completion-item-kind-class = 7;
define constant $completion-item-kind-keyword = 14;
define constant $completion-item-kind-constant = 21;

define constant $insert-text-format-snippet = 2;

// Whether the client can fill in a completion that has places for arguments: f(${1:x}, ${2:y})
// https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#snippet_syntax
define variable *snippets?* :: <boolean> = #f;

define function client-has-snippets?
    (initialize-params :: <string-table>) => (snippets? :: <boolean>)
  let found = initialize-params;
  for (key in #("capabilities", "textDocument", "completion", "completionItem", "snippetSupport"))
    found := instance?(found, <table>) & element(found, key, default: #f);
  end;
  found == #t
end function;

// Text that's to be as it is in a snippet.
define function escape-snippet
    (text :: <string>) => (snippet :: <string>)
  let escaped = make(<stretchy-vector>);
  for (char in text)
    if (member?(char, "$}\\"))
      add!(escaped, '\\');
    end;
    add!(escaped, char);
  end;
  as(<string>, escaped)
end function;

// A call with a place for each of its arguments.
define function make-call-snippet
    (name :: <string>, arguments :: <sequence>) => (snippet :: <string>)
  let places = map(method (argument, number)
                     format-to-string("${%d:%s}", number, escape-snippet(argument))
                   end,
                   arguments, range(from: 1));
  concatenate(escape-snippet(name), "(", join(places, ", "), ")$0")
end function;

// Clients ask again, as more is typed, if there are more completions than this.
define constant $maximum-completions = 200;


// --- ErrorCodes ---

// Define by JSON
define constant $parse-error :: <integer> = -32700;
define constant $invalid-request :: <integer> = -32600;
define constant $method-not-found :: <integer> = -32601;
define constant $invalid-params :: <integer> = -32602;
define constant $internal-error :: <integer> = -32603;
define constant $server-error-start :: <integer> = -32099;
define constant $server-error-end :: <integer> = -32000;
define constant $server-not-initialized :: <integer> = -32002;
define constant $unknown-error-code :: <integer> = -32001;
// Defined by LSP
define constant $request-cancelled :: <integer> = -32800;
define constant $content-modified :: <integer> = -32801;

define function default-error-message
    (code :: <integer>) => (message :: <string>)
  select (code)
    $parse-error => "Parse error";
    $invalid-request => "Invalid request";
    $method-not-found => "Method not found";
    $invalid-params => "Invalid parameters";
    $internal-error => "Internal error";
    $server-error-start => "Server Error Start";
    $server-error-end => "Server Error End";
    $server-not-initialized => "Server not initialized";
    $unknown-error-code => "Unknown error code";
    $request-cancelled => "Request cancelled";
    $content-modified => "Content modified";
    otherwise => "(code not defined)";
  end select
end function;


// --- Message types ---

define constant $message-type-error = 1;
define constant $message-type-warning = 2;
define constant $message-type-info = 3;
define constant $message-type-log = 4;

define method window/show-message
    (msg-type :: <integer>, session :: <session>, fmt :: <string>, #rest args) => ()
  let msg = apply(format-to-string, fmt, args);
  let params = json("type", msg-type, "message", msg);
  send-notification(session, "window/showMessage", params);
end method;

define constant show-error   = curry(window/show-message, $message-type-error);
define constant show-warning = curry(window/show-message, $message-type-warning);
define constant show-info    = curry(window/show-message, $message-type-info);
define constant show-log     = curry(window/show-message, $message-type-log);


// --- Structures ---

// This roughly corresponds to the Structures section of the LSP spec.

// It may be worth defining Dylan classes for these basic LSP objects, for
// clarity and type checking. Also to/from-json methods.

// Make a json Range object. bpos and epos are Position objects.
// https://microsoft.github.io/language-server-protocol/specifications/specification-3-15/#range
define function make-lsp-range (bpos, epos)
  json("start", bpos, "end", epos)
end function;

// Make json for a Position object. Line and character are both zero-based.
// https://microsoft.github.io/language-server-protocol/specifications/specification-3-15/#position
define function make-lsp-position (line, character)
  json("line", line, "character", character)
end function;

// Make json for a Location that's a range.
// https://microsoft.github.io/language-server-protocol/specifications/specification-3-15/#location
define function make-lsp-location (doc :: <string>, start-line, start-character, end-line, end-character)
  let start-pos = make-lsp-position(start-line, start-character);
  let end-pos = make-lsp-position(end-line, end-character);
  json("uri", doc, "range", make-lsp-range(start-pos, end-pos))
end function;

// Decode a Position json object.  Note line and character are zero-based.
// https://microsoft.github.io/language-server-protocol/specifications/specification-3-15/#position
define function decode-lsp-position
    (position) => (line :: <integer>, character :: <integer>)
  let line = position["line"];
  let character = position["character"];
  values(line, character)
end function;

// What the "character" of a Position counts: bytes, if this is "utf-8", or UTF-16 code units,
// if it's "utf-16". The client says which it knows in the "initialize" request, and the server
// chooses. It's UTF-16 if nothing is said.
// https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#positionEncodingKind
define variable *position-encoding* :: <string> = "utf-16";

// UTF-8 is best, as lines are kept as UTF-8, and the compiler's columns count bytes.
define function choose-position-encoding
    (initialize-params :: <string-table>) => (encoding :: <string>)
  let encodings = initialize-params;
  for (key in #("capabilities", "general", "positionEncodings"))
    encodings := instance?(encodings, <table>) & element(encodings, key, default: #f);
  end;
  if (instance?(encodings, <sequence>) & member?("utf-8", encodings, test: \=))
    "utf-8"
  else
    "utf-16"
  end
end function;

// How many UTF-16 code units a character has, counted at its first byte in UTF-8.
define function utf-16-units
    (byte :: <character>) => (units :: <integer>)
  let code = as(<integer>, byte);
  case
    code >= #x80 & code < #xC0 => 0; // Not the first byte.
    code >= #xF0 => 2;               // A surrogate pair.
    otherwise => 1;
  end
end function;

// Convert a Position's character to an index into its line. One past the end of the line stays
// as far past it.
define function character-to-index
    (line :: <string>, character :: <integer>, #key encoding = *position-encoding*)
 => (index :: <integer>)
  if (encoding = "utf-8")
    character
  else
    let index = 0;
    let units = 0;
    while (index < line.size
             & (units < character | utf-16-units(line[index]) = 0))
      units := units + utf-16-units(line[index]);
      index := index + 1;
    end;
    index + max(0, character - units)
  end
end function;

// Convert an index into a line, or one of the compiler's columns, to a Position's character.
define function index-to-character
    (line :: <string>, index :: <integer>, #key encoding = *position-encoding*)
 => (character :: <integer>)
  if (encoding = "utf-8")
    index
  else
    let units = 0;
    for (byte in line, i from 0 below index)
      units := units + utf-16-units(byte);
    end;
    units + max(0, index - line.size)
  end
end function;

// Create a MarkupContent json object.
// https://microsoft.github.io/language-server-protocol/specifications/specification-3-15/#markupContent
define function make-lsp-markup-content (txt, #key markdown?)
  let kind = if (markdown?)
               "markdown"
             else
               "plaintext"
             end;
  json("value", txt,
       "kind", kind)
end function;

