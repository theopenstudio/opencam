import { test } from 'node:test';
import assert from 'node:assert/strict';
import { links } from '../../src/guest/links.ts';

/** The addresses that became links, as read. Whatever happens, the message stays as it was. */
function found(message: string): string[] {
  const parts = links(message);
  assert.equal(parts.map((p) => p.text).join(''), message);
  return parts.filter((p) => p.href).map((p) => p.text);
}

test('an address in mixed text is a link, and several are', () => {
  assert.deepEqual(links('See https://a.example/x?y=1#z now'), [
    { text: 'See ' },
    { text: 'https://a.example/x?y=1#z', href: 'https://a.example/x?y=1#z' },
    { text: ' now' },
  ]);
  assert.deepEqual(found('HTTP://A.example\nand http://127.0.0.1:8080/b\n\nhttps://c.example'), ['HTTP://A.example', 'http://127.0.0.1:8080/b', 'https://c.example']);
});

test("the sentence's own punctuation is not part of the address", () => {
  for (const after of ['.', ',', '!', '?', ':', ';', ')', ']', '}', '"', "'", '”', '...', ').', '?")']) {
    assert.deepEqual(found(`Go to https://a.example/x${after}`), ['https://a.example/x'], after);
  }
  assert.deepEqual(found('(https://a.example) “https://b.example” <https://c.example>'), ['https://a.example', 'https://b.example', 'https://c.example']);
  assert.deepEqual(found('(see https://a.example/Film_(1999)).'), ['https://a.example/Film_(1999)']);
});

test('a very long address is one link', () => {
  const long = `https://a.example/${'x'.repeat(900)}`;
  assert.deepEqual(found(`here ${long}.`), [long]);
});

test('nothing but http and https is a link', () => {
  for (const message of [
    'example.com', 'www.example.com', 'mailto:a@example.com', 'ftp://a.example',
    'javascript:alert(1)', "javascript:fetch('https://a.example')", 'JavaScript:https://a.example',
    'data:text/html,https://a.example', 'file:///etc/hosts', 'xhttps://a.example',
    'https://', 'https://.', 'http:///x', 'https://a b', '',
  ]) {
    const expected = message === 'https://a b' ? ['https://a'] : [];
    assert.deepEqual(found(message), expected, message);
  }
});

test('HTML in a message is only text, also around an address', () => {
  assert.deepEqual(found('<script>alert(1)</script>'), []);
  assert.deepEqual(found('<a href="https://a.example/x">click</a>'), ['https://a.example/x']);
  assert.deepEqual(links('https://a.example/"><img src=x onerror=alert(1)>')[0], { text: 'https://a.example/', href: 'https://a.example/' });
});
