Module: lsp-dylan-test-suite

define test test-choose-position-encoding ()
  local method choose (#rest encodings)
          choose-position-encoding
            (json("capabilities", json("general", json("positionEncodings", encodings))))
        end;
  assert-equal("utf-8", choose("utf-8", "utf-16"));
  assert-equal("utf-8", choose("utf-16", "utf-8"));
  assert-equal("utf-16", choose("utf-16"));
  assert-equal("utf-16", choose("utf-32", "utf-16"));
  assert-equal("utf-16", choose-position-encoding(json("capabilities", json("general", json()))));
  assert-equal("utf-16", choose-position-encoding(json("capabilities", json())));
  assert-equal("utf-16", choose-position-encoding(json()));
end test;

// The characters of this are 1, 2, 3 and 4 bytes in UTF-8, and 1, 1, 1 and 2 units in UTF-16.
define constant $line = "a\<c3>\<a9>\<e2>\<82>\<ac>\<f0>\<9f>\<98>\<80>b";

define test test-utf-16-positions ()
  let to-index = rcurry(character-to-index, encoding:, "utf-16");
  let to-character = rcurry(index-to-character, encoding:, "utf-16");
  for (character in #(0, 1, 2, 3, 5, 6), index in #(0, 1, 3, 6, 10, 11))
    assert-equal(index, to-index($line, character));
    assert-equal(character, to-character($line, index));
  end;
  // Past the end of the line.
  assert-equal(13, to-index($line, 8));
  assert-equal(8, to-character($line, 13));
  assert-equal(3, to-index("", 3));
end test;

define test test-utf-8-positions ()
  for (index from 0 to $line.size + 1)
    assert-equal(index, character-to-index($line, index, encoding: "utf-8"));
    assert-equal(index, index-to-character($line, index, encoding: "utf-8"));
  end;
end test;

define test test-client-has-snippets? ()
  local method params (completion-item)
          json("capabilities",
               json("textDocument", json("completion", json("completionItem", completion-item))))
        end;
  assert-true(client-has-snippets?(params(json("snippetSupport", #t))));
  assert-false(client-has-snippets?(params(json("snippetSupport", #f))));
  assert-false(client-has-snippets?(params(json())));
  assert-false(client-has-snippets?(json()));
end test;

define test test-make-call-snippet ()
  assert-equal("f()$0", make-call-snippet("f", #()));
  assert-equal("f(${1:x}, ${2:y-z})$0", make-call-snippet("f", #("x", "y-z")));
  assert-equal("\\$f(${1:\\$x})$0", make-call-snippet("$f", #("$x")));
end test;
