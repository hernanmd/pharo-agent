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
	"The refactoring engine rewrites every reference in the image, symbols and class names in THIS method included, so the scratch names below are strings only."
	| result |
	self makeScratchClass: 'ZzPa9A' asSymbol slots: #(  ).
	self makeScratchClass: 'ZzPa9B' asSymbol slots: #(  ).
	(Smalltalk globals at: 'ZzPa9B' asSymbol) compile: 'make ^ ZzPa9A new' classified: 'test'.
	result := self server renameClass: 'ZzPa9A' to: 'ZzPa9R'.
	self assert: result equals: 'ok'.
	self assert: ((Smalltalk globals at: 'ZzPa9B' asSymbol) >> 'make' asSymbol) sourceCode equals: 'make ^ ZzPa9R new'.
	self deny: (Smalltalk globals includesKey: 'ZzPa9A' asSymbol)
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
	"The refactoring engine rewrites every reference in the image, symbols and class names in THIS method included, so the scratch names below are strings only."
	| a b |
	a := self makeScratchClass: 'ZzPa11A' asSymbol slots: #(  ).
	b := self makeScratchClass: 'ZzPa11B' asSymbol slots: #(  ).
	a compile: 'zzOldName: x ^ x' classified: 'test'.
	b compile: 'call ^ ZzPa11A new zzOldName: 3' classified: 'test'.
	self assert: (self server renameMethod: 'zzOldName:' in: 'ZzPa11A' to: 'zzNewName:') equals: 'ok'.
	self assert: (a includesSelector: 'zzNewName:' asSymbol).
	self deny: (a includesSelector: 'zzOldName:' asSymbol).
	self assert: (b >> 'call' asSymbol) sourceCode equals: 'call ^ ZzPa11A new zzNewName: 3'.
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
	"Fluid class definition: ZzPa22B is a subclass of the scratch class a."
	b := (a << #ZzPa22B) package: 'LLM-Pharo-Agent-Tests-Scratch'; install.
	b compile: 'zzUp ^ 7' classified: 'test'.
	self assert: (self server pullUpMethod: 'zzUp' from: 'ZzPa22B') equals: 'ok'.
	self assert: ((Smalltalk globals at: #ZzPa22A) includesSelector: #zzUp).
	self deny: ((Smalltalk globals at: #ZzPa22B) includesSelector: #zzUp).
	"The engine refuses to push down from a class that is referenced (this test method names it) and not abstract."
	self assert: (self server pushDownMethod: 'zzUp' from: 'ZzPa22A') equals: 'ERROR: refactoring warning, not applied: ZzPa22A is not an abstract class.'
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testRenameMethodRefusesWhenOtherClassesImplementIt [
	"The refactoring engine rewrites every reference in the image, symbols and class names in THIS method included, so the scratch names below are strings only."
	| a b result |
	a := self makeScratchClass: 'ZzPa30A' asSymbol slots: #(  ).
	b := self makeScratchClass: 'ZzPa30B' asSymbol slots: #(  ).
	a compile: 'zzShared ^ 1' classified: 'test'.
	b compile: 'zzShared ^ 2' classified: 'test'.
	result := self server renameMethod: 'zzShared' in: 'ZzPa30A' to: 'zzRenamed'.
	self assert: (result beginsWith: 'ERROR: not renamed').
	self assert: (result includesSubstring: 'ZzPa30B>>zzShared').
	self assert: (a includesSelector: 'zzShared' asSymbol).
	self assert: (self server renameMethod: 'zzShared' in: 'ZzPa30A' to: 'zzRenamed' allImplementors: true) equals: 'ok'.
	self assert: (a includesSelector: 'zzRenamed' asSymbol).
	self assert: (b includesSelector: 'zzRenamed' asSymbol)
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

{ #category : 'running' }
PharoMcpServerDevWorkflowTest >> agentRepository [
	"The pharo-agent Iceberg repository, or a skip that says why: the Iceberg tests need this repository registered (an image
	 built from the pharo-agent checkout)."

	^ IceRepository registry
		  detect: [ :r | r name = 'pharo-agent' ]
		  ifNone: [ self skip: 'pharo-agent is not registered in Iceberg in this image; the Iceberg tool tests need it' ]
]

{ #category : 'running' }
PharoMcpServerDevWorkflowTest >> makeProbeClassInRepository: aName [
	"A scratch class in LLM-Pharo-Agent-Tests, a package of the pharo-agent repository, so Iceberg sees it as a change.
	 tearDown removes it. Nothing is compiled into PharoMcpServer."

	^ Object << aName asSymbol
		  package: 'LLM-Pharo-Agent-Tests';
		  install
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testErrorsAreMcpErrorResults [
	"Review B3: a failure or refusal is an MCP error result, a normal answer is not."

	self assert: (self server toolResult: 'ERROR: something') isError.
	self deny: (self server toolResult: 'ok') isError.
	self assert: (self server toolResult: (self server removeClassNamed: 'NoSuchClassZz' force: false)) isError
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSideArgument [
	"Review B4: side is parsed on its own, booleans are booleans."
	| class |
	self assert: (self server classSideFrom: 'class').
	self deny: (self server classSideFrom: 'instance').
	self deny: (self server classSideFrom: nil).
	self assert: (self server classSideFrom: true).
	self assert: (self server booleanFrom: true default: false).
	self deny: (self server booleanFrom: false default: true).
	self assert: (self server booleanFrom: 'class' default: false) equals: false.
	class := self makeScratchClass: #ZzPa32A slots: #(  ).
	self server compileMethodSource: 'zzMeta ^ 1' forClassNamed: 'ZzPa32A' protocol: 'test' classSide: (self server classSideFrom: 'class').
	self assert: (class classSide includesSelector: #zzMeta).
	self deny: (class includesSelector: #zzMeta)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSetSuperclassKeepsTraits [
	"Review item 5: the class's trait composition survives a superclass change."
	| a b |
	a := self makeScratchClass: #ZzPa41A slots: #(  ).
	b := Object << #ZzPa41B
		     traits: { TComparable };
		     package: 'LLM-Pharo-Agent-Tests-Scratch';
		     install.
	self assert: (self server setSuperclassOf: 'ZzPa41B' to: 'ZzPa41A') equals: 'ok: ZzPa41B superclass is now ZzPa41A'.
	b := Smalltalk globals at: #ZzPa41B.
	self assert: b superclass equals: a.
	self assert: (b traitComposition includesTrait: TComparable)
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceDiffReportsAProbeClass [
	| result |
	self agentRepository.
	self makeProbeClassInRepository: #ZzPa42Probe.
	result := self server iceDiffFor: 'pharo-agent'.
	self assert: (result includesSubstring: 'Addition class ZzPa42Probe')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceDiffSeesAnUnflaggedChange [
	"ir_dev #85: a change Iceberg has not flagged (the package flag is cleared after the edit) still shows up."
	| repo result |
	repo := self agentRepository.
	self makeProbeClassInRepository: #ZzPa43Probe.
	(repo workingCopy packageNamed: 'LLM-Pharo-Agent-Tests') beClean.
	result := self server iceDiffFor: 'pharo-agent'.
	self assert: (result includesSubstring: 'Addition class ZzPa43Probe')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceLoadRefusesWhatItWouldOverwrite [
	"Review B1: the image has a definition that differs from the commit; without overwrite the load refuses and lists it."
	| target original result |
	self agentRepository.
	"a committed method of this package, changed in the image for the duration of the test and restored in ensure"
	target := McpHttpTransportWithoutSocket.
	original := (target >> #stop) sourceCode.
	[ target compile: original , String cr , String tab , '"zzReviewProbe"' classified: 'operations'.
	  result := self server iceLoad: 'pharo-agent' packages: 'LLM-Pharo-Agent-Tests' overwrite: false.
	  self assert: (result beginsWith: 'ERROR: nothing loaded.').
	  self assert: (result includesSubstring: 'McpHttpTransportWithoutSocket>>stop').
	  self assert: ((target >> #stop) sourceCode includesSubstring: 'zzReviewProbe') ]
		ensure: [ target compile: original classified: 'operations' ]
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceLoadReportsAMissingPackage [
	"Review B1: a package that is not in the repository or not in the commit is a failure, not 'loaded 0, failed 0'."

	self agentRepository.
	self assert: (self server iceLoad: 'NoSuchRepo' packages: 'X' overwrite: false) equals: 'ERROR: repository not found: NoSuchRepo'.
	self assert: ((self server iceLoad: 'pharo-agent' packages: 'NoSuchPackageZz' overwrite: false) beginsWith: 'ERROR: nothing loaded.').
	self assert: ((self server iceLoad: 'pharo-agent' packages: '' overwrite: false) beginsWith: 'ERROR')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testIceLoadHappyPath [
	"Review B1: loading a real package that matches the commit loads its definitions and reports no failure."
	| repo result |
	repo := self agentRepository.
	(self server modifiedDefinitionsIn: repo packages: #( 'LLM-Pharo-Agent-Tests' )) ifNotEmpty: [
		^ self skip: 'LLM-Pharo-Agent-Tests differs from the head commit in this image; the happy path needs a clean package' ].
	result := self server iceLoad: 'pharo-agent' packages: 'LLM-Pharo-Agent-Tests' overwrite: false.
	self deny: (result beginsWith: 'ERROR').
	self assert: (result includesSubstring: 'LLM-Pharo-Agent-Tests: loaded ').
	self assert: (result includesSubstring: ', failed 0')
]

{ #category : 'tests' }
PharoMcpServerDevWorkflowTest >> testSafeCommitRefusals [
	"Review B2: every refusal is an ERROR answer; the branch must be named and current; protected branches need consent."
	| repo current |
	self assert: (self server iceSafeCommit: 'NoSuchRepo' message: 'x' branch: 'b' allowProtectedBranch: false) equals: 'ERROR: repository not found: NoSuchRepo'.
	repo := self agentRepository.
	current := repo branch name.
	self assert: (self server iceSafeCommit: 'pharo-agent' message: '  ' branch: current allowProtectedBranch: false) equals: 'ERROR: empty commit message'.
	self assert: ((self server iceSafeCommit: 'pharo-agent' message: 'x' branch: nil allowProtectedBranch: false) beginsWith: 'ERROR: name the branch').
	self assert: ((self server iceSafeCommit: 'pharo-agent' message: 'x' branch: current , '-zz' allowProtectedBranch: false) beginsWith: 'ERROR: the current branch is').
	self assert: ((self server iceSafeCommit: 'pharo-agent' message: 'x') beginsWith: 'ERROR: name the branch').
	(self server protectedBranchNames includes: current) ifTrue: [
		self assert: ((self server iceSafeCommit: 'pharo-agent' message: 'x' branch: current allowProtectedBranch: false) beginsWith: 'ERROR: refusing to commit on') ].
	self assert: (self server protectedBranchNames includes: 'patch')
]
