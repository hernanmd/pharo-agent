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

	(Smalltalk globals keys select: [ :k | k beginsWith: 'ZzPa' ]) do: [ :n | self removeScratch: n ].
	super tearDown
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testBindingReferences [
	| result |
	self makeScratchClass: #ZzPa0A slots: #(  ).
	(Smalltalk globals at: #ZzPa0A) addClassVarNamed: #Shared.
	(Smalltalk globals at: #ZzPa0A) compile: 'readShared ^ Shared' classified: 'test'.
	result := self server bindingReferencesIn: 'ZzPa0A' named: 'Shared'.
	self assert: result equals: 'ZzPa0A>>readShared'.
	self assert: (self server bindingReferencesIn: 'ZzPa0A' named: 'NoSuchThing') equals: 'ERROR: no class variable, pool variable or global NoSuchThing visible from ZzPa0A'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testClassVariables [
	| result |
	self makeScratchClass: #ZzPa1A slots: #(  ).
	result := self server addClassVariables: 'One, Two' to: 'ZzPa1A'.
	self assert: result equals: 'One
Two'.
	(Smalltalk globals at: #ZzPa1A) compile: 'useOne ^ One' classified: 'test'.
	self assert: ((self server removeClassVariables: 'One' from: 'ZzPa1A') beginsWith: 'ERROR: One is referenced').
	self assert: (self server removeClassVariables: 'Two' from: 'ZzPa1A') equals: 'One'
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
	class := self makeScratchClass: #ZzPa5A slots: #( #alpha ).
	class compile: 'alpha ^ alpha' classified: 'test'.
	class compile: 'alpha: x alpha := x' classified: 'test'.
	class compile: 'bump alpha := alpha + 1. ^ alpha' classified: 'test'.
	result := self server instVarReferencesIn: 'ZzPa5A' named: 'alpha'.
	self assert: (result includesSubstring: 'ZzPa5A>>alpha (read)').
	self assert: (result includesSubstring: 'ZzPa5A>>alpha: (write)').
	self assert: (result includesSubstring: 'ZzPa5A>>bump (read write)').
	self assert: (self server instVarReferencesIn: 'ZzPa5A' named: 'beta') equals: 'ERROR: no instance variable beta in ZzPa5A'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRecategorizeMethod [
	| class |
	class := self makeScratchClass: #ZzPa6A slots: #(  ).
	class compile: 'foo ^ 1' classified: 'one'.
	self assert: (self server recategorizeMethod: 'foo' in: 'ZzPa6A' protocol: 'two' classSide: false) equals: 'ok'.
	self assert: (class >> #foo) protocolName equals: 'two'.
	self assert: (self server recategorizeMethod: 'nope' in: 'ZzPa6A' protocol: 'two' classSide: false) equals: 'ERROR: selector not found: nope'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRemoveClassRefusesReferencedClass [
	| class result |
	class := self makeScratchClass: #ZzPa7A slots: #(  ).
	self makeScratchClass: #ZzPa7B slots: #(  ).
	(Smalltalk globals at: #ZzPa7B) compile: 'make ^ ZzPa7A new' classified: 'test'.
	result := self server removeClassNamed: 'ZzPa7A' force: false.
	self assert: (result beginsWith: 'ERROR: not removed').
	self assert: (result includesSubstring: 'ZzPa7B>>make').
	self assert: (Smalltalk globals includesKey: #ZzPa7A).
	self assert: (self server removeClassNamed: 'ZzPa7A' force: true) equals: 'removed ZzPa7A'.
	self deny: (Smalltalk globals includesKey: #ZzPa7A)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRemoveUnreferencedClass [

	self makeScratchClass: #ZzPa8A slots: #(  ).
	self assert: (self server removeClassNamed: 'ZzPa8A' force: false) equals: 'removed ZzPa8A'.
	self assert: (self server removeClassNamed: 'ZzPa8A' force: false) equals: 'ERROR: class not found: ZzPa8A'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameClassRewritesReferences [
	| result |
	self makeScratchClass: #ZzPa9A slots: #(  ).
	self makeScratchClass: #ZzPa9B slots: #(  ).
	(Smalltalk globals at: #ZzPa9B) compile: 'make ^ ZzPa9A new' classified: 'test'.
	result := self server renameClass: 'ZzPa9A' to: 'ZzPa9R'.
	self assert: result equals: 'ok'.
	self assert: ((Smalltalk globals at: #ZzPa9B) >> #make) sourceCode equals: 'make ^ ZzPa9R new'.
	self deny: (Smalltalk globals includesKey: #ZzPa9A)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameInstanceVariableRewritesMethods [
	| class |
	class := self makeScratchClass: #ZzPa10A slots: #( #alpha ).
	class compile: 'alpha ^ alpha' classified: 'test'.
	self assert: (self server renameInstanceVariable: 'alpha' to: 'gamma' in: 'ZzPa10A') equals: 'ok'.
	self assert: ((Smalltalk globals at: #ZzPa10A) >> #alpha) sourceCode equals: 'alpha ^ gamma'.
	self assert: ((Smalltalk globals at: #ZzPa10A) instVarNames) equals: #( #gamma )
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameMethodRewritesSenders [
	| a b |
	a := self makeScratchClass: #ZzPa11A slots: #(  ).
	b := self makeScratchClass: #ZzPa11B slots: #(  ).
	a compile: 'zzOldName: x ^ x' classified: 'test'.
	b compile: 'call ^ ZzPa11A new zzOldName: 3' classified: 'test'.
	self assert: (self server renameMethod: 'zzOldName:' in: 'ZzPa11A' to: 'zzNewName:') equals: 'ok'.
	self assert: (a includesSelector: #zzNewName:).
	self deny: (a includesSelector: #zzOldName:).
	self assert: (b >> #call) sourceCode equals: 'call ^ ZzPa11A new zzNewName: 3'.
	self assert: (self server renameMethod: 'zzNewName:' in: 'ZzPa11A' to: 'two:args:') equals: 'ERROR: selectors must have the same number of arguments'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSetClassComment [
	| class |
	class := self makeScratchClass: #ZzPa12A slots: #(  ).
	self assert: (self server setCommentOf: 'ZzPa12A' to: 'hello') equals: 'ok'.
	self assert: class comment equals: 'hello'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSetSuperclassKeepsMethods [
	| a b |
	a := self makeScratchClass: #ZzPa13A slots: #(  ).
	b := self makeScratchClass: #ZzPa13B slots: #(  ).
	b compile: 'one ^ 1' classified: 'test'.
	self assert: (self server setSuperclassOf: 'ZzPa13B' to: 'ZzPa13A') equals: 'ok: ZzPa13B superclass is now ZzPa13A'.
	b := Smalltalk globals at: #ZzPa13B.
	self assert: b superclass equals: a.
	self assert: (b includesSelector: #one)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testAddAndRemoveClassSideInstanceVariables [
	| class |
	class := self makeScratchClass: #ZzPa20A slots: #(  ).
	self assert: (self server addClassSideInstanceVariables: 'one two' to: 'ZzPa20A') equals: 'one
two'.
	self assert: (self server addClassSideInstanceVariables: 'two three' to: 'ZzPa20A') equals: 'one
two
three'.
	class classSide compile: 'useOne ^ one' classified: 'test'.
	self assert: ((self server removeClassSideInstanceVariables: 'one' from: 'ZzPa20A') beginsWith: 'ERROR: one is used').
	self assert: (self server removeClassSideInstanceVariables: 'two three' from: 'ZzPa20A') equals: 'one'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceLoadUnknownRepositoryAndPackage [

	self assert: (self server iceLoad: 'NoSuchRepo' packages: 'X') equals: 'ERROR: repository not found: NoSuchRepo'.
	IceRepository registry detect: [ :r | r name = 'pharo-agent' ] ifNone: [ ^ self skip: 'pharo-agent is not an Iceberg repository here' ].
	self assert: ((self server iceLoad: 'pharo-agent' packages: 'NoSuchPackage') includesSubstring: 'NoSuchPackage: ERROR not a package')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testMoveMethod [
	| a b |
	a := self makeScratchClass: #ZzPa21A slots: #(  ).
	b := self makeScratchClass: #ZzPa21B slots: #(  ).
	a compile: 'zzMoved ^ 42' classified: 'moved protocol'.
	self assert: ((self server moveMethod: 'zzMoved' from: 'ZzPa21A' to: 'ZzPa21B') beginsWith: 'ok: moved').
	self deny: (a includesSelector: #zzMoved).
	self assert: (b >> #zzMoved) protocolName equals: 'moved protocol'.
	self assert: (self server moveMethod: 'zzMoved' from: 'ZzPa21A' to: 'ZzPa21B') equals: 'ERROR: selector not found: zzMoved'.
	a compile: 'zzMoved ^ 1' classified: 'x'.
	self assert: (self server moveMethod: 'zzMoved' from: 'ZzPa21A' to: 'ZzPa21B') equals: 'ERROR: ZzPa21B already defines zzMoved'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testPullUpAndPushDownMethod [
	| a b |
	a := self makeScratchClass: #ZzPa22A slots: #(  ).
	b := Smalltalk globals at: #ZzPa22A.
	b := (a << #ZzPa22B) package: 'LLM-Pharo-Agent-Tests-Scratch'; install.
	b compile: 'zzUp ^ 7' classified: 'test'.
	self assert: (self server pullUpMethod: 'zzUp' from: 'ZzPa22B') equals: 'ok'.
	self assert: ((Smalltalk globals at: #ZzPa22A) includesSelector: #zzUp).
	self deny: ((Smalltalk globals at: #ZzPa22B) includesSelector: #zzUp).
	"The engine refuses to push down from a class that is referenced (this test method names it) and not abstract."
	self assert: (self server pushDownMethod: 'zzUp' from: 'ZzPa22A') equals: 'ERROR: ZzPa22A is not an abstract class.'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameMethodRefusesWhenOtherClassesImplementIt [
	| a b result |
	a := self makeScratchClass: #ZzPa30A slots: #(  ).
	b := self makeScratchClass: #ZzPa30B slots: #(  ).
	a compile: 'zzShared ^ 1' classified: 'test'.
	b compile: 'zzShared ^ 2' classified: 'test'.
	result := self server renameMethod: 'zzShared' in: 'ZzPa30A' to: 'zzRenamed'.
	self assert: (result beginsWith: 'ERROR: not renamed').
	self assert: (result includesSubstring: 'ZzPa30B>>zzShared').
	self assert: (a includesSelector: #zzShared).
	self assert: (self server renameMethod: 'zzShared' in: 'ZzPa30A' to: 'zzRenamed' allImplementors: true) equals: 'ok'.
	self assert: (a includesSelector: #zzRenamed).
	self assert: (b includesSelector: #zzRenamed)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSafeCommitRefusals [
	| repo |
	self assert: (self server iceSafeCommit: 'NoSuchRepo' message: 'x') equals: 'ERROR: repository not found: NoSuchRepo'.
	repo := IceRepository registry detect: [ :r | r name = 'pharo-agent' ] ifNone: [ ^ self skip: 'pharo-agent is not an Iceberg repository here' ].
	self assert: (self server iceSafeCommit: 'pharo-agent' message: '  ') equals: 'ERROR: empty commit message'.
	(#( 'dev' 'main' 'master' ) includes: repo branch name)
		ifTrue: [ self assert: ((self server iceSafeCommit: 'pharo-agent' message: 'x') beginsWith: 'ERROR: refusing to commit on') ]
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testCompileWarnsOnUndeclaredVariable [
	| result |
	self makeScratchClass: #ZzPa31A slots: #(  ).
	result := self server compileMethodSource: 'zzUses ^ ZzPaNoSuchGlobal31 foo' forClassNamed: 'ZzPa31A' protocol: 'test' classSide: false.
	self assert: (result includesSubstring: 'WARNING: undeclared variables: ZzPaNoSuchGlobal31').
	result := self server compileMethodSource: 'zzFine ^ 1' forClassNamed: 'ZzPa31A' protocol: 'test' classSide: false.
	self deny: (result includesSubstring: 'WARNING')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSideClassMeansClassSide [
	| class |
	class := self makeScratchClass: #ZzPa32A slots: #(  ).
	self assert: (self server booleanFrom: 'class' default: false).
	self deny: (self server booleanFrom: 'instance' default: true).
	self server compileMethodSource: 'zzMeta ^ 1' forClassNamed: 'ZzPa32A' protocol: 'test' classSide: (self server booleanFrom: 'class' default: false).
	self assert: (class classSide includesSelector: #zzMeta).
	self deny: (class includesSelector: #zzMeta)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceDiffSeesAnUnflaggedChange [
	"ir_dev #85: a change Iceberg has not flagged (here: the package flag is cleared after the edit) still shows up."
	| repo pkg result |
	repo := IceRepository registry detect: [ :r | r name = 'pharo-agent' ] ifNone: [ ^ self skip: 'pharo-agent is not an Iceberg repository here' ].
	PharoMcpServer compile: 'zzUnflaggedProbe ^ 1' classified: 'tests'.
	[ pkg := repo workingCopy packageNamed: 'LLM-Pharo-Agent'.
	  pkg beClean.
	  result := self server iceDiffFor: 'pharo-agent' ] ensure: [ PharoMcpServer removeSelector: #zzUnflaggedProbe ].
	self assert: (result includesSubstring: 'Addition PharoMcpServer>>zzUnflaggedProbe')
]
