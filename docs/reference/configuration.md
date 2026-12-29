# Configuration

English | [中文](configuration.zh.md)

The deployment's configuration as a surface may read and change: what `config/describe`
answers, what `config/set` changes, and what neither of them discloses.

## Scope

This document fixes the configuration contract: the deployment's configuration as a
settings surface sees it, the two methods that read and change it, and what a change means.
It does not define how a request travels — the transport and the message envelope are
[Protocol](protocol.md)'s — and it does not define what any component's own configuration
fields are; that is the component's own contract. It does not define interface settings
(theme, view state): those belong to the interface server's surface contract, not to this
one.

The methods travel on the protocol's wire: one connection, the transport [Protocol](protocol.md) fixes. This
document fixes their semantics; [Protocol](protocol.md) fixes how a message reaches the
harness at all.

## The deployment's configuration

**`config/describe` answers the deployment's configuration, one entry per component.** Each
entry names a component id and the configuration that component is running with.

```
config/describe  →  { components: [ { id, config } ] }
```

**`config/set { component, field, value }` changes one field of one component's configuration
and answers the field's new value.** A write is atomic and whole: what is written is a
complete document, and a value the deployment refuses is refused rather than half-written.

**A field names one entry of that component's configuration,** never the whole document: a
settings surface edits what a component is configured by, not the instance document's shape.

**A secret is described, never disclosed.** A field that names a credential answers that a
credential is set, not its value.

**A change is written, not applied on the spot.** Who reloads, and when, is the deployment's;
the protocol says what the configuration now reads.

**A field's kind is the component's own declaration, and the describe answer carries it.** A
component states, for each field it configures, what kind of value that field holds — a name
from a set, a number, true or false, a list — and, where the field is a choice, the values it
admits. `config/describe` answers that schema beside the configuration; a settings surface
draws a control from it, and a field the component declared nothing about is drawn as free
text rather than guessed at. **A write is read as the kind its field declares**: the wire
carries every scalar as text (protocol.md §Transport), so a number written back unread would
become its digits and a name a string the component no longer recognises. A value the declared
kind does not admit is refused, and the document is left as it was.

## What this contract does not do

| It is not | Whose |
|:--|:--|
| The transport a message travels on | [Protocol](protocol.md) |
| What a component's configuration fields mean | The component's own contract |
| Interface settings: theme, view state, renderer preference | The interface server's surface contract |
| A settings surface's layout | The interface's |

**Interface settings are not deployment configuration.** Which theme a renderer shows, or
where a reader last stopped, is the interface server's own state and its surface contract's
subject; this document is about the document a deployment runs from.
