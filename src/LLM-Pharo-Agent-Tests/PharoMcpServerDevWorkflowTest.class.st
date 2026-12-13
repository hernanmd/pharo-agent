"
I test the dev-workflow tools of PharoMcpServer (image identity, Iceberg drift and refresh, refactorings, class shape edits, variable references) on throwaway classes. I call the server directly, bypassing the MCP transport.
"
Class {
	#name : 'PharoMcpServerDevWorkflowTest',
	#superclass : 'TestCase',
	#category : 'LLM-Pharo-Agent-Tests',
	#package : 'LLM-Pharo-Agent-Tests'
}

{ #category : 'running' }
PharoMcpServerDevWorkflowTest >> makeScratchClass: aName slots: aSlotList [

	^ Object << aName asSymbol
		  slots: aSlotList;
		  package: 'LLM-Pharo-Agent-Tests-Scratch';
		  install
]

{ #category : 'running' }
PharoMcpServerDevWorkflowTest >> removeScratch: aName [

	(Smalltalk globals at: aName asSymbol ifAbsent: [ nil ]) ifNotNil: [ :c | c removeFromSystem ]
]

{ #category : 'running' }
PharoMcpServerDevWorkflowTest >> server [

	^ PharoMcpServer default
]

{ #category : 'running' }
PharoMcpServerDevWorkflowTest >> tearDown [

	#( #ZzPaDevA #ZzPaDevB #ZzPaDevRenamed ) do: [ :n | self removeScratch: n ].
	super tearDown
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testBindingReferences [
	| result |
	self makeScratchClass: #ZzPaDevA slots: #(  ).
	(Smalltalk globals at: #ZzPaDevA) addClassVarNamed: #Shared.
	(Smalltalk globals at: #ZzPaDevA) compile: 'readShared ^ Shared' classified: 'test'.
	result := self server bindingReferencesIn: 'ZzPaDevA' named: 'Shared'.
	self assert: result equals: 'ZzPaDevA>>#readShared'.
	self assert: (self server bindingReferencesIn: 'ZzPaDevA' named: 'NoSuchThing') equals: 'ERROR: no class variable, pool variable or global NoSuchThing visible from ZzPaDevA'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testClassVariables [
	| result |
	self makeScratchClass: #ZzPaDevA slots: #(  ).
	result := self server addClassVariables: 'One, Two' to: 'ZzPaDevA'.
	self assert: result equals: 'One
Two'.
	(Smalltalk globals at: #ZzPaDevA) compile: 'useOne ^ One' classified: 'test'.
	self assert: ((self server removeClassVariables: 'One' from: 'ZzPaDevA') beginsWith: 'ERROR: One is referenced').
	self assert: (self server removeClassVariables: 'Two' from: 'ZzPaDevA') equals: 'One'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceDiffAndRefreshUnknownRepository [

	self assert: (self server iceDiffFor: 'NoSuchRepo') equals: 'ERROR: repository not found: NoSuchRepo'.
	self assert: (self server iceRefresh: 'NoSuchRepo') equals: 'ERROR: repository not found: NoSuchRepo'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceDiffReportsAddedMethod [
	| repo result |
	repo := IceRepository registry detect: [ :r | r name = 'pharo-agent' ] ifNone: [ ^ self skip: 'pharo-agent is not an Iceberg repository here' ].
	PharoMcpServer compile: 'zzDiffProbe ^ 1' classified: 'tests'.
	[ result := self server iceDiffFor: 'pharo-agent' ] ensure: [ PharoMcpServer removeSelector: #zzDiffProbe ].
	self assert: (result includesSubstring: 'Addition PharoMcpServer>>zzDiffProbe')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testImageInfo [
	| result |
	result := self server imageInfo.
	self assert: (result includesSubstring: 'role=').
	self assert: (result includesSubstring: 'image=').
	self assert: (result includesSubstring: 'mcpPort=')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testInstVarReferences [
	| class result |
	class := self makeScratchClass: #ZzPaDevA slots: #( #alpha ).
	class compile: 'alpha ^ alpha' classified: 'test'.
	class compile: 'alpha: x alpha := x' classified: 'test'.
	class compile: 'bump alpha := alpha + 1. ^ alpha' classified: 'test'.
	result := self server instVarReferencesIn: 'ZzPaDevA' named: 'alpha'.
	self assert: (result includesSubstring: 'ZzPaDevA>>#alpha (read)').
	self assert: (result includesSubstring: 'ZzPaDevA>>#alpha: (write)').
	self assert: (result includesSubstring: 'ZzPaDevA>>#bump (read write)').
	self assert: (self server instVarReferencesIn: 'ZzPaDevA' named: 'beta') equals: 'ERROR: no instance variable beta in ZzPaDevA'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRecategorizeMethod [
	| class |
	class := self makeScratchClass: #ZzPaDevA slots: #(  ).
	class compile: 'foo ^ 1' classified: 'one'.
	self assert: (self server recategorizeMethod: 'foo' in: 'ZzPaDevA' protocol: 'two' classSide: false) equals: 'ok'.
	self assert: (class >> #foo) protocolName equals: 'two'.
	self assert: (self server recategorizeMethod: 'nope' in: 'ZzPaDevA' protocol: 'two' classSide: false) equals: 'ERROR: selector not found: nope'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRemoveClassRefusesReferencedClass [
	| class result |
	class := self makeScratchClass: #ZzPaDevA slots: #(  ).
	self makeScratchClass: #ZzPaDevB slots: #(  ).
	(Smalltalk globals at: #ZzPaDevB) compile: 'make ^ ZzPaDevA new' classified: 'test'.
	result := self server removeClassNamed: 'ZzPaDevA' force: false.
	self assert: (result beginsWith: 'ERROR: not removed').
	self assert: (result includesSubstring: 'ZzPaDevB>>#make').
	self assert: (Smalltalk globals includesKey: #ZzPaDevA).
	self assert: (self server removeClassNamed: 'ZzPaDevA' force: true) equals: 'removed ZzPaDevA'.
	self deny: (Smalltalk globals includesKey: #ZzPaDevA)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRemoveUnreferencedClass [

	self makeScratchClass: #ZzPaDevA slots: #(  ).
	self assert: (self server removeClassNamed: 'ZzPaDevA' force: false) equals: 'removed ZzPaDevA'.
	self assert: (self server removeClassNamed: 'ZzPaDevA' force: false) equals: 'ERROR: class not found: ZzPaDevA'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameClassRewritesReferences [
	| result |
	self makeScratchClass: #ZzPaDevA slots: #(  ).
	self makeScratchClass: #ZzPaDevB slots: #(  ).
	(Smalltalk globals at: #ZzPaDevB) compile: 'make ^ ZzPaDevA new' classified: 'test'.
	result := self server renameClass: 'ZzPaDevA' to: 'ZzPaDevRenamed'.
	self assert: result equals: 'ok'.
	self assert: ((Smalltalk globals at: #ZzPaDevB) >> #make) sourceCode equals: 'make ^ ZzPaDevRenamed new'.
	self deny: (Smalltalk globals includesKey: #ZzPaDevA)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameInstanceVariableRewritesMethods [
	| class |
	class := self makeScratchClass: #ZzPaDevA slots: #( #alpha ).
	class compile: 'alpha ^ alpha' classified: 'test'.
	self assert: (self server renameInstanceVariable: 'alpha' to: 'gamma' in: 'ZzPaDevA') equals: 'ok'.
	self assert: ((Smalltalk globals at: #ZzPaDevA) >> #alpha) sourceCode equals: 'alpha ^ gamma'.
	self assert: ((Smalltalk globals at: #ZzPaDevA) instVarNames) equals: #( #gamma )
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameMethodRewritesSenders [
	| a b |
	a := self makeScratchClass: #ZzPaDevA slots: #(  ).
	b := self makeScratchClass: #ZzPaDevB slots: #(  ).
	a compile: 'oldName: x ^ x' classified: 'test'.
	b compile: 'call ^ ZzPaDevA new oldName: 3' classified: 'test'.
	self assert: (self server renameMethod: 'oldName:' in: 'ZzPaDevA' to: 'newName:') equals: 'ok'.
	self assert: (a includesSelector: #newName:).
	self deny: (a includesSelector: #oldName:).
	self assert: (b >> #call) sourceCode equals: 'call ^ ZzPaDevA new newName: 3'.
	self assert: (self server renameMethod: 'newName:' in: 'ZzPaDevA' to: 'two:args:') equals: 'ERROR: selectors must have the same number of arguments'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSetClassComment [
	| class |
	class := self makeScratchClass: #ZzPaDevA slots: #(  ).
	self assert: (self server setCommentOf: 'ZzPaDevA' to: 'hello') equals: 'ok'.
	self assert: class comment equals: 'hello'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSetSuperclassKeepsMethods [
	| a b |
	a := self makeScratchClass: #ZzPaDevA slots: #(  ).
	b := self makeScratchClass: #ZzPaDevB slots: #(  ).
	b compile: 'one ^ 1' classified: 'test'.
	self assert: (self server setSuperclassOf: 'ZzPaDevB' to: 'ZzPaDevA') equals: 'ok: ZzPaDevB superclass is now ZzPaDevA'.
	b := Smalltalk globals at: #ZzPaDevB.
	self assert: b superclass equals: a.
	self assert: (b includesSelector: #one)
]
