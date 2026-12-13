Class {
	#name : 'PharoMcpServer',
	#superclass : 'Object',
	#instVars : [
		'server',
		'transport',
		'port',
		'sendersCache'
	],
	#classVars : [
		'DefaultInstance'
	],
	#category : 'LLM-Pharo-Agent-Core',
	#package : 'LLM-Pharo-Agent',
	#tag : 'Core'
}

{ #category : 'accessing' }
PharoMcpServer class >> default [

	^ DefaultInstance ifNil: [ DefaultInstance := self new ]
]

{ #category : 'accessing' }
PharoMcpServer class >> defaultPort [

	^ 4046
]

{ #category : 'accessing' }
PharoMcpServer class >> portFromEnvironment [

	| value |
	value := OSPlatform current environment
		         at: 'PHARO_MCP_PORT'
		         ifAbsent: [ self defaultPort printString ].
	^ value asNumber
]

{ #category : 'accessing' }
PharoMcpServer class >> resetDefault [

	<script>
	DefaultInstance ifNotNil: [
			[ DefaultInstance stop ]
				on: Exception
				do: [ :ex |
						Transcript
							show: ex printString;
							cr ] ].
	DefaultInstance := nil
]

{ #category : 'accessing' }
PharoMcpServer class >> start [

	^ self startOn: self portFromEnvironment
]

{ #category : 'accessing' }
PharoMcpServer class >> startOn: aPortNumber [

	| instance |
	instance := self default.
	instance port: aPortNumber.
	instance start.
	^ instance
]

{ #category : 'accessing' }
PharoMcpServer class >> stop [

	DefaultInstance ifNotNil: [ DefaultInstance stop ]
]

{ #category : 'helpers - slots' }
PharoMcpServer >> addInstanceVariable: aName in: className [
	^ self addInstanceVariables: { aName } in: className
]

{ #category : 'helpers - slots' }
PharoMcpServer >> addInstanceVariables: nameList in: className [
	"Add the given instance variables to className (skipping names already present), preserving methods.
	 nameList may be a string (comma/space separated) or a collection. Answers a status string."
	| toAdd result |
	toAdd := (self normalizedNamesFrom: nameList) collect: [ :each | each asSymbol ].
	toAdd ifEmpty: [ ^ 'ERROR: no instance variable names provided' ].
	result := self
		updateSlotsInClassNamed: className
		with: [ :current |
			| set |
			set := current asOrderedCollection.
			toAdd do: [ :n | (set includes: n) ifFalse: [ set add: n ] ].
			set asArray ].
	result isString ifTrue: [ ^ result ].
	^ 'Added instance variables to ' , className , '. Current: ' , String cr , (String cr join: result)
]

{ #category : 'navigation' }
PharoMcpServer >> allCallsOnClass: aClassName [

	^ self allCallsOnClass: aClassName offset: nil limit: nil
]

{ #category : 'navigation' }
PharoMcpServer >> allCallsOnClass: aClassName offset: anOffset limit: aLimit [

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self
		  linesAsText: (self
				   cachedLinesAt: {
						   #classRefs.
						   class name }
				   ifAbsent: [ class allCallsOn ])
		  offset: anOffset
		  limit: aLimit
]

{ #category : 'reflection' }
PharoMcpServer >> allInstVarNamesOf: aClassName [
	"Answer a textual list of every instance variable name known to the class hierarchy."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: class allInstVarNames
]

{ #category : 'reflection' }
PharoMcpServer >> allSlotsOf: aClassName [
	"Answer a textual list of all slots visible in the class hierarchy, one slot per line, formatted as name=>(classOfSlot)."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines:
		  (class allSlots collect: [ :s | s printString ])
]

{ #category : 'private' }
PharoMcpServer >> behaviorNamed: aName classSide: aBoolean [

	| behavior |
	behavior := self classNamed: aName.
	behavior ifNil: [ ^ nil ].
	^ aBoolean
		  ifTrue: [ behavior classSide ]
		  ifFalse: [ behavior ]
]

{ #category : 'private - formatting' }
PharoMcpServer >> booleanAsText: aBoolean [
	"Answer true/false as the strings true/false."

	^ aBoolean
		  ifTrue: [ 'true' ]
		  ifFalse: [ 'false' ]
]

{ #category : 'private' }
PharoMcpServer >> booleanFrom: anObject default: aBoolean [

	anObject ifNil: [ ^ aBoolean ].
	(anObject isKindOf: Boolean) ifTrue: [ ^ anObject ].
	(anObject isString or: [ anObject respondsTo: #asString ]) ifTrue: [
		| value |
		value := anObject asString trimBoth asLowercase.
		(#( 'true' 'yes' '1' ) includes: value) ifTrue: [ ^ true ].
		(#( 'false' 'no' '0' ) includes: value) ifTrue: [ ^ false ] ].
	^ aBoolean
]

{ #category : 'caching' }
PharoMcpServer >> cachedLinesAt: aKey ifAbsent: aBlock [
	"Answer the cached SORTED Array of printString lines for navigation query aKey, computing it with
	 aBlock (which returns a collection of CompiledMethods) on a miss. The sort is decorate-sort-undo so
	 each printString is built once; the result is cached so later paging over the same query is free."

	^ self sendersCache at: aKey ifAbsentPut: [
			  (aBlock value collect: [ :m | m printString ]) asArray sort: [
				  :a
				  :b | a <= b ] ]
]

{ #category : 'batch' }
PharoMcpServer >> changeImpactOf: aClassName selector: aSelectorOrNil [
	"References + senders + subclasses + implementors in one cached pass. If aSelectorOrNil is given, also
	 the senders/implementors of that selector. Each list is pre-sorted line text (reuses the senders
	 cache). Answers a neutral dict of { kind -> {count, lines} } so JSON and IR-ISON both project cleanly."

	| class result |
	class := self classNamed: aClassName.
	class ifNil: [
			^ Dictionary new
				  at: 'error' put: 'class not found: ' , aClassName;
				  yourself ].
	result := Dictionary new.
	result at: 'className' put: class name.
	result at: 'classReferences' put: (self impactEntryLines: (self
				  cachedLinesAt: {
						  #classRefs.
						  class name }
				  ifAbsent: [ class allCallsOn ])).
	result at: 'subclasses' put: (self impactEntryLines:
			 (class allSubclasses collect: [ :c | c name ]) asSortedCollection
				 asArray).
	aSelectorOrNil ifNotNil: [ :sel |
			| symbol |
			symbol := sel trimBoth asSymbol.
			result at: 'selector' put: symbol asString.
			result at: 'senders' put: (self impactEntryLines: (self
						  cachedLinesAt: {
								  #senders.
								  symbol }
						  ifAbsent: [ SystemNavigation default allSendersOf: symbol ])).
			result at: 'implementors' put: (self impactEntryLines:
					 ((SystemNavigation default allImplementorsOf: symbol) collect: [
						  :m | m methodClass name , '>>' , m selector ])
						 asSortedCollection asArray) ].
	^ result
]

{ #category : 'helpers - class comment' }
PharoMcpServer >> classCommentOf: aClassName [
	| class |

	(class := self classNamed: aClassName)
		ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ class comment
]

{ #category : 'batch' }
PharoMcpServer >> classDigestFor: aClassName side: aSide includeSources: aSelectorListOrBool [
	"One-call class overview. aSide: 'instance' | 'class' | 'both' (default instance). includeSources:
	 true = all selectors on the chosen side(s); an array = only those; false/nil = none. Answers a neutral
	 dict: definition(s), comment, superclasses, instanceVariables, protocol->selector map, and the
	 requested method sources. Replaces the class_source + fan-out of method_source/protocol calls."

	| class result sides |
	class := self classNamed: aClassName.
	class ifNil: [
			^ Dictionary new
				  at: 'error' put: 'class not found: ' , aClassName;
				  yourself ].
	result := Dictionary new.
	result at: 'className' put: class name.
	result at: 'comment' put: (class hasComment
			 ifTrue: [ class comment ]
			 ifFalse: [ nil ]).
	result
		at: 'superclasses'
		put: (class allSuperclasses collect: [ :c | c name ]) asArray.
	result at: 'instanceVariables' put: class allInstVarNames asArray.
	sides := aSide = 'both'
		         ifTrue: [ { 'instance'. 'class' } ]
		         ifFalse: [ { (aSide ifNil: [ 'instance' ]) } ].
	result at: 'sides' put: (sides collect: [ :s |
			 self
				 digestSideFor: class
				 side: s
				 includeSources: aSelectorListOrBool ]) asArray.
	^ result
]

{ #category : 'helpers - class comment' }
PharoMcpServer >> classHasComment: aClassName [
	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self booleanAsText: class hasComment
]

{ #category : 'private' }
PharoMcpServer >> classNamed: aName [

	^ Smalltalk globals at: aName trimBoth asSymbol ifAbsent: [ nil ]
]

{ #category : 'helpers - class side' }
PharoMcpServer >> classSideSourceFor: aClassName [

	| class stream |

	(class := self classNamed: aClassName)
		ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	class := class classSide.
	stream := String new writeStream.
	stream
		nextPutAll: class definitionString;
		cr;
		cr;
		nextPutAll: '"--- methods ---"';
		cr.
	(class selectors asSortedCollection: [ :a :b | a < b ]) do: [ :sel |
			stream
				nextPutAll: sel;
				cr ].
	^ stream contents
]

{ #category : 'private' }
PharoMcpServer >> classSourceFor: aClassName [

	| class stream |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	stream := String new writeStream.
	stream
		nextPutAll: class definitionString;
		cr;
		cr;
		nextPutAll: '"--- methods ---"';
		cr.
	(class selectors asSortedCollection: [ :a :b | a < b ]) do: [ :sel |
			stream
				nextPutAll: sel;
				cr ].
	^ stream contents
]

{ #category : 'compilation' }
PharoMcpServer >> compileMethodSource: sourceCode forClassNamed: className protocol: protocolName classSide: classSideBoolean [

	| behavior selector unescaped |
	behavior := self behaviorNamed: className classSide: classSideBoolean.
	behavior 
		ifNil: [ ^ 'ERROR: class not found: ' , className ].
	unescaped := self unescapeSmalltalkSource: sourceCode.
	selector := self mutateImageDuring: [
		            behavior compile: unescaped classified: protocolName ].
	^ 'Compiled ' , behavior name , '>>' , selector , (self undeclaredWarningFor: behavior >> selector)
]

{ #category : 'modification' }
PharoMcpServer >> undeclaredWarningFor: aCompiledMethod [
	"Pharo compiles a method that names an undeclared variable without an error. Answer a warning naming those variables, or an empty string."

	| names |
	names := (aCompiledMethod literals select: [ :lit |
		          lit isVariableBinding and: [ (lit isKindOf: UndeclaredVariable) or: [ Undeclared includesKey: lit key ] ] ])
		         collect: [ :lit | lit key asString ].
	names isEmpty ifTrue: [ ^ '' ].
	^ String cr , 'WARNING: undeclared variables: ' , (', ' join: names asSet asSortedCollection)
]

{ #category : 'xref' }
PharoMcpServer >> implementorsOf: aSelector [
	"Methods implementing aSelector anywhere in the image. Tolerates a class whose selector cache disagrees with its method dictionary (SystemNavigation>>allImplementorsOf: fails on one)."

	| result |
	result := OrderedCollection new.
	SystemNavigation default allBehaviorsDo: [ :b |
		(b includesSelector: aSelector) ifTrue: [
			(b compiledMethodAt: aSelector ifAbsent: [ nil ]) ifNotNil: [ :m | result add: m ] ] ].
	^ result
]

{ #category : 'private' }
PharoMcpServer >> createClassNamed: className superclassName: superclassName packageName: packageName tag: tagName instanceVariables: instanceVariables classVariables: classVariables [

	| existingClass superclass builder createdClass sharedVariableNames |
	existingClass := self classNamed: className.
	existingClass ifNotNil: [ ^ 'ERROR: class already exists: ' , className ].
	superclass := self classNamed: superclassName.
	superclass ifNil: [ ^ 'ERROR: superclass not found: ' , superclassName ].
	PackageOrganizer default ensurePackage: packageName.
	builder := superclass << className asSymbol.
	builder package: packageName.
	tagName ifNotNil: [
		| trimmedTag |
		trimmedTag := tagName trimBoth.
		trimmedTag ifNotEmpty: [ builder tag: trimmedTag ] ].
	builder slots: (self normalizedNamesFrom: instanceVariables).
	sharedVariableNames := self normalizedNamesFrom: classVariables.
	sharedVariableNames isEmpty ifFalse: [ builder sharedVariables: sharedVariableNames ].
	createdClass := self mutateImageDuring: [ builder install ].
	^ 'Created class ' , createdClass name , ' in package ' , createdClass package name
]

{ #category : 'private' }
PharoMcpServer >> deferToUi: aBlock [
	"Run the given block on the UI process so that opening a browser
	 works even when called from a background process (HTTP handler)."

	self currentWorld worldState defer: aBlock
]

{ #category : 'batch' }
PharoMcpServer >> digestSideFor: aClass side: aSideString includeSources: aSelectorListOrBool [
	"One side (instance or class) of a class digest: definition, protocol->selectors map, and the chosen
	 method sources. Selectors sorted; protocols sorted; deterministic."

	| behavior wanted methods protocolMap sources |
	behavior := aSideString = 'class'
		            ifTrue: [ aClass classSide ]
		            ifFalse: [ aClass ].
	methods := behavior selectors asSortedCollection asArray.
	protocolMap := Dictionary new.
	behavior protocolNames asSortedCollection do: [ :p |
			protocolMap
				at: p asString
				put:
					((behavior selectorsInProtocol: p) asSortedCollection asArray
						 collect: [ :s | s asString ]) ].
	wanted := aSelectorListOrBool isNil
		          ifTrue: [ #(  ) ]
		          ifFalse: [
				          aSelectorListOrBool == true
					          ifTrue: [ methods ]
					          ifFalse: [
							          aSelectorListOrBool == false
								          ifTrue: [ #(  ) ]
								          ifFalse: [
								          aSelectorListOrBool collect: [ :s | s asString ] ] ] ].
	sources := wanted collect: [ :sel |
			           Dictionary new
				           at: 'selector' put: sel asString;
				           at: 'found'
				           put: (behavior includesSelector: sel asSymbol);
				           at: 'source'
				           put: ((behavior includesSelector: sel asSymbol)
						            ifTrue: [ (behavior >> sel asSymbol) sourceCode ]
						            ifFalse: [ nil ]);
				           yourself ].
	^ Dictionary new
		  at: 'side' put: aSideString;
		  at: 'definition' put: behavior definitionString;
		  at: 'selectorCount' put: methods size;
		  at: 'protocols' put: protocolMap;
		  at: 'sources' put: sources asArray;
		  yourself
]

{ #category : 'modification' }
PharoMcpServer >> ensureProtocol: aProtocol in: aClassName [
	"Ensure the given protocol exists on the class (creating it if necessary). Returns the protocol name."

	| class protocol |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	protocol := class ensureProtocol: aProtocol.
	^ protocol name asString
]

{ #category : 'evaluation' }
PharoMcpServer >> evaluateSource: aString [
	"Evaluate the given Smalltalk source and return its printString. Errors
	 bubble up to the caller (McpTool catches them and reports them as tool errors)."
	| result unescaped |
	unescaped := self unescapeSmalltalkSource: aString.
	result := OpalCompiler new
			source: unescaped;
			evaluate.
	^ result 
		ifNil: [ 'nil' ] 
		ifNotNil: [ result printString ]
]

{ #category : 'reflection' }
PharoMcpServer >> extensionSelectorsOf: aClassName [
	"Answer a textual list of the extension selectors (methods defined outside the class own package) for the given class."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: class extensionSelectors
]

{ #category : 'caching' }
PharoMcpServer >> flushSendersCache [
	"Drop all memoized navigation results. Called on any image method change via SystemAnnouncer, and
	 safe to call directly. Does not re-create the dictionary so an in-flight reader keeps its own ref."

	sendersCache ifNotNil: [ sendersCache removeAll ]
]

{ #category : 'reflection' }
PharoMcpServer >> hasInstVarNamed: aName in: aClassName [
	"Answer true if the given class defines an instance variable with the given name."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self booleanAsText: (class hasInstVarNamed: aName)
]

{ #category : 'reflection' }
PharoMcpServer >> hasSlotNamed: aName in: aClassName [
	"Answer true if a slot with the given name exists in the class hierarchy. Wraps Class>>hasSlot: by first resolving the slot by name from allSlots."

	| class slot |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	slot := class allSlots
		        detect: [ :s | s name = aName asSymbol ]
		        ifNone: [ ^ self booleanAsText: false ].
	^ self booleanAsText: (class hasSlot: slot)
]

{ #category : 'iceberg' }
PharoMcpServer >> iceRepositoryNamed: aString [
	"Answer the IceRepository matching aString, or nil if not found"

	^ IceRepository registry
		  detect: [ :r | r name = aString ]
		  ifNone: [ nil ]
]

{ #category : 'batch' }
PharoMcpServer >> impactEntryLines: sortedLines [
	"Wrap a pre-sorted Array of lines as a { count, lines } entry for a change-impact result."

	^ Dictionary new
		  at: 'count' put: sortedLines size;
		  at: 'lines' put: sortedLines asArray;
		  yourself
]

{ #category : 'initialization' }
PharoMcpServer >> initialize [

	super initialize.
	port := self class defaultPort.
	server := nil.
	transport := nil
]

{ #category : 'reflection' }
PharoMcpServer >> instVarNamesOf: aClassName [
	"Answer a textual list of the instance variable names defined locally on the class (not inherited)."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: class instVarNames
]

{ #category : 'reflection' }
PharoMcpServer >> isMetaClass: aClassName [
	"Answer true if the class side of the given class is a metaclass. Direct wrapper of Class>>isMeta which is true for metaclasses and false for regular classes."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self booleanAsText: class isMeta
]

{ #category : 'accessing' }
PharoMcpServer >> isRunning [

	^ transport isNotNil and: [ transport isRunning ]
]

{ #category : 'formatting' }
PharoMcpServer >> linesAsText: sortedLines offset: anOffset limit: aLimit [
	"Page an already-sorted Array of string lines and prefix a # count header. offset default 0,
	 limit nil = all. The header always states the total; when a window is shown it says the range."

	| total lo hi window |
	total := sortedLines size.
	lo := (anOffset ifNil: [ 0 ]) max: 0.
	hi := aLimit ifNil: [ total ] ifNotNil: [ lo + aLimit min: total ].
	window := lo >= total
		          ifTrue: [ #(  ) ]
		          ifFalse: [ sortedLines copyFrom: lo + 1 to: hi ].
	^ String streamContents: [ :s |
			  s
				  nextPutAll: '# ';
				  print: total;
				  nextPutAll: ' result(s)'.
			  (aLimit notNil and: [ total > window size ]) ifTrue: [
					  s
						  nextPutAll: ', showing ';
						  print: lo;
						  nextPutAll: '..';
						  print: lo + window size;
						  nextPutAll: ' (pass offset/limit to page)' ].
			  s cr.
			  window do: [ :line |
					  s
						  nextPutAll: line;
						  cr ] ]
]

{ #category : 'navigation' }
PharoMcpServer >> localSendersOf: aSymbolString in: aClassName [

	^ self
		  localSendersOf: aSymbolString
		  in: aClassName
		  offset: nil
		  limit: nil
]

{ #category : 'navigation' }
PharoMcpServer >> localSendersOf: aSymbolString in: aClassName offset: anOffset limit: aLimit [

	| class selector |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	selector := aSymbolString trimBoth asSymbol.
	^ self
		  linesAsText: (self
				   cachedLinesAt: {
						   #localSenders.
						   class name.
						   selector }
				   ifAbsent: [ class allLocalCallsOn: selector ])
		  offset: anOffset
		  limit: aLimit
]

{ #category : 'reflection' }
PharoMcpServer >> localSlotsOf: aClassName [
	"Answer a textual list of slots defined locally on the class (not inherited), one per line."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines:
		  (class localSlots collect: [ :s | s printString ])
]

{ #category : 'navigation' }
PharoMcpServer >> methodSendersOf: aSelector [
	"Textual list of every method in the image that sends aSelector, # count header then one per line,
	 sorted. Cached per selector; flushed on any image method change."

	^ self methodSendersOf: aSelector offset: nil limit: nil
]

{ #category : 'navigation' }
PharoMcpServer >> methodSendersOf: aSelector offset: anOffset limit: aLimit [

	| selector |
	selector := aSelector trimBoth asSymbol.
	^ self
		  linesAsText: (self
				   cachedLinesAt: {
						   #senders.
						   selector }
				   ifAbsent: [ SystemNavigation default allSendersOf: selector ])
		  offset: anOffset
		  limit: aLimit
]

{ #category : 'private' }
PharoMcpServer >> methodSourceFor: aClassName selector: aSelector [

	| class selector |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	selector := aSelector trimBoth asSymbol.
	(class includesSelector: selector) ifFalse: [
		^ 'ERROR: selector not found: ' , aClassName , '>>' , aSelector ].
	^ (class >> selector) sourceCode
]

{ #category : 'helpers - method source' }
PharoMcpServer >> methodSourceFor: aClassName selector: aSelector classSide: classSideBoolean [

	| behavior selector |
	behavior := self
		            behaviorNamed: aClassName
		            classSide: classSideBoolean.
	behavior 
		ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	selector := aSelector trimBoth asSymbol.
	(behavior includesSelector: selector) 
		ifFalse: [ ^ 'ERROR: selector not found: ' , behavior name , '>>' , aSelector ].
	^ (behavior >> selector) sourceCode
]

{ #category : 'batch' }
PharoMcpServer >> methodSourcesFor: refArray [
	"Batch source fetch. refArray is an array of 'Class>>selector' (or 'Class class>>selector') strings.
	 Answers a neutral result dict: { results: [ {ref, className, selector, classSide, found, source|error} ] }.
	 One call replaces N pharo_method_source calls — the most common hand-rolled WriteStream pattern."

	| rows |
	rows := (refArray ifNil: [ #(  ) ]) collect: [ :ref |
		        self oneMethodSourceRow: ref ].
	^ Dictionary new
		  at: 'results' put: rows asArray;
		  at: 'count' put: rows size;
		  yourself
]

{ #category : 'modification' }
PharoMcpServer >> moveClass: aClassName toPackage: aPackage tag: aTag [
	"Move the named class to the given package and tag. Returns 'moved to <package>-<tag>' on success or an ERROR string."
	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	class package: aPackage tag: aTag.
	^ 'moved to ' , aPackage , '-' , aTag
]

{ #category : 'private' }
PharoMcpServer >> mutateImageDuring: aBlock [
	"Evaluate aBlock with EpMonitor disabled, returning the block's result."

	| result |
	(Smalltalk globals includesKey: #EpMonitor) ifTrue: [
			(Smalltalk globals at: #EpMonitor) current disableDuring: [
				result := aBlock value ].
			^ result ].
	^ aBlock value
]

{ #category : 'private' }
PharoMcpServer >> normalizedNamesFrom: anObject [

	anObject ifNil: [ ^ #(  ) ].
	anObject isString ifTrue: [
		| trimmed |
		trimmed := anObject trimBoth.
		trimmed isEmpty ifTrue: [ ^ #(  ) ].
		^ (((trimmed copyReplaceAll: ',' with: ' ') substrings: ' ')
			   collect: [ :each | each trimBoth ])
			  select: [ :each | each isNotEmpty ] ].
	((anObject respondsTo: #collect:) and: [ anObject respondsTo: #asArray ]) ifTrue: [
		^ ((anObject collect: [ :each | each asString trimBoth ])
			   select: [ :each | each isNotEmpty ]) asArray ].
	^ { anObject asString trimBoth }
]

{ #category : 'batch' }
PharoMcpServer >> oneMethodSourceRow: aRef [
	"Resolve one 'Class>>selector' or 'Class class>>selector' reference to a result row."

	| ref parts classPart classSide class behavior selector row |
	row := Dictionary new.
	ref := aRef trimBoth.
	row at: 'ref' put: ref.
	parts := ref substrings: '>>'.
	parts size = 2 ifFalse: [
			^ row
				  at: 'found' put: false;
				  at: 'error' put: 'malformed ref (expected Class>>selector)';
				  yourself ].
	classPart := parts first trimBoth.
	classSide := classPart endsWith: ' class'.
	classPart := classSide
		             ifTrue: [
		             (classPart copyFrom: 1 to: classPart size - 6) trimBoth ]
		             ifFalse: [ classPart ].
	selector := parts second trimBoth.
	row
		at: 'className' put: classPart;
		at: 'selector' put: selector;
		at: 'classSide' put: classSide.
	class := self classNamed: classPart.
	class ifNil: [
			^ row
				  at: 'found' put: false;
				  at: 'error' put: 'class not found';
				  yourself ].
	behavior := classSide
		            ifTrue: [ class classSide ]
		            ifFalse: [ class ].
	(behavior includesSelector: selector asSymbol) ifFalse: [
			^ row
				  at: 'found' put: false;
				  at: 'error' put: 'selector not found';
				  yourself ].
	row
		at: 'found' put: true;
		at: 'source' put: (behavior >> selector asSymbol) sourceCode.
	^ row
]

{ #category : 'accessing' }
PharoMcpServer >> port [

	^ port
]

{ #category : 'accessing' }
PharoMcpServer >> port: aPortNumber [

	port := aPortNumber asNumber
]

{ #category : 'batch' }
PharoMcpServer >> projectResult: aNeutralObject [
	"Project a neutral result (Dictionary / Array / scalar) to pretty JSON text. The generic Pharo MCP
	 server emits JSON only; it deliberately does NOT depend on SmtIR / ISON (that would invert the
	 layering — SmtIR depends on this MCP framework, not the reverse)."

	^ STONJSON toStringPretty: aNeutralObject
]

{ #category : 'batch' }
PharoMcpServer >> projectResult: aNeutralObject format: aFormatStringOrNil [
	"Project a neutral result (Dictionary / Array / scalar) to tool-result text: pretty JSON (default) or
	 IsonGraph ('ison'), the token-efficient columnar format. IsonGraph lives in the neutral ISON-Core
	 package (no SMT dependency), so using it here keeps LLM-Pharo-Agent free of any SmtIR coupling.
	 Unknown format falls back to JSON — a presentation choice must never fail a tool call."

	(aFormatStringOrNil notNil and: [
		 aFormatStringOrNil asString = 'ison' ]) ifTrue: [
		^ IsonGraphWriter new documentFor: aNeutralObject ].
	^ STONJSON toStringPretty: aNeutralObject
]

{ #category : 'helpers - protocols' }
PharoMcpServer >> protocolNamesOf: aClassName side: sideString [

	| behavior |
	behavior := self
		            behaviorNamed: aClassName
		            classSide: (self classSideFrom: sideString).
	behavior ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: behavior protocolNames asSortedCollection
]

{ #category : 'tool registration' }
PharoMcpServer >> registerBasicToolsOn: aServer [

	aServer addTool: (McpTool
			 name: 'pharo_eval'
			 description:
			 'Evaluate a Smalltalk expression in the live Pharo image. Returns the printString of the result.'
			 inputSchema: (McpSchema
					  object:
					  { ('code' -> (McpSchema string: 'Smalltalk source to evaluate')) }
					  required: #( 'code' ))
			 handler: [ :args |
				 McpToolResult successText:
					 (self evaluateSource: (args at: 'code')) ]).

	"Tool 7: pharo_compile_method"
	aServer addTool: (McpTool
		name: 'pharo_compile_method'
		description:'Compile a method in the given class. Returns the compiled selector on success. Optionally specify a protocol and/or class side (metaclass).'
		inputSchema: (McpSchema
			object: {(
				'className' -> McpSchema string).
				('selector' -> (McpSchema string: 'The method selector, used to validate after compilation')).
				('sourceCode' -> McpSchema string).
				('protocol' -> (McpSchema string: 'Optional protocol/category name')).
				('side' -> (McpSchema enum: #( 'instance' 'class' )))}
			required: #('className' 'selector' 'sourceCode'))
		handler: [:args |
			McpToolResult successText: (self
				compileMethodSource: (args at: 'sourceCode')
				forClassNamed: (args at: 'className')
				protocol: (args at: 'protocol' ifAbsent: [nil])
				classSide: (self classSideFrom: (args at: 'side' ifAbsent: [ nil ])))]).

	"Tool 8: pharo_create_class"
	aServer addTool: (McpTool
		name: 'pharo_create_class'
		description:'Create a new class using Fluid syntax (<<). Requires superclass name, class name, package. Optionally tag, instance variables (comma/space-separated), class variables.'
		inputSchema: (McpSchema
			object: {(
				'className' -> (McpSchema string: 'Name of the new class to create')).
				('superclassName' -> (McpSchema string: 'Name of the superclass')).
				('packageName' -> McpSchema string).
				('tag' -> (McpSchema string: 'Optional tag within the package')).
				('instanceVariables' -> (McpSchema string: 'Optional comma or space-separated instance variable names')).
				('classVariables' -> (McpSchema string: 'Optional comma or space-separated class variable names'))}
			required: #('className' 'superclassName' 'packageName'))
		handler: [:args |
			McpToolResult successText: (self
				createClassNamed: (args at: 'className')
				superclassName: (args at: 'superclassName')
				packageName: (args at: 'packageName')
				tag: (args at: 'tag' ifAbsent: [nil])
				instanceVariables: (args at: 'instanceVariables' ifAbsent: [nil])
				classVariables: (args at: 'classVariables' ifAbsent: [nil]))]).

	aServer addTool: (McpTool
			 name: 'pharo_class_source'
			 description: 'Return the class definition and the list of selectors for a class.'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self classSourceFor: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_method_source'
			 description: 'Return the source of a single method.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string) }
					  required: #( 'className' 'selector' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  methodSourceFor: (args at: 'className')
							  selector: (args at: 'selector')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_selectors_in_protocol'
			 description:
			 'Answer every selector of the class hierarchy that lives in the named protocol.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('protocol' -> McpSchema string) }
					  required: #( 'className' 'protocol' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  selectorsInProtocol: (args at: 'protocol')
							  of: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_extension_selectors'
			 description:
			 'Answer every extension selector (method defined in another package than the class own) on the class.'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self extensionSelectorsOf: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_is_meta'
			 description: 'Answer true if the class side of the given class is a metaclass. Direct wrapper of Class>>isMeta.'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
				 McpToolResult successText:
					 (self isMetaClass: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_ensure_protocol'
			 description: 'Ensure the named protocol exists on the class, creating it if necessary. Returns the protocol name.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('protocol' -> McpSchema string) }
					  required: #( 'className' 'protocol' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self
							  ensureProtocol: (args at: 'protocol')
							  in: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_remove_method'
			 description:
			 'Remove the named method from the given class. Returns "removed" on success, "not present" if the method was not present.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string) }
					  required: #( 'className' 'selector' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self
							  removeMethod: (args at: 'selector')
							  from: (args at: 'className')) ]).
]

{ #category : 'tools' }
PharoMcpServer >> registerBatchToolsOn: aServer [
	"Higher-level tools that collapse the multi-call / hand-rolled-eval patterns the session-store usage
	 profile showed agents repeating (batch source fetch, class overview, test run, change impact). Each is
	 read-only, deterministic, and accepts an optional format (json default | ison) projected via
	 IsonGraphWriter from the neutral ISON-Core package — so this server gets the token-efficient output
	 WITHOUT depending on SmtIR. The granular tools remain; these are additive."

	| fmt |
	fmt := [ :args | args at: 'format' ifAbsent: [ nil ] ].

	aServer addTool: (McpTool
			 name: 'pharo_method_sources'
			 description:
			 'Batch source fetch: given refs (array of "Class>>selector" or "Class class>>selector"), return each one''s source in a single call. Replaces N pharo_method_source calls. Each result row: {ref, className, selector, classSide, found, source|error}. Optional format: json (default) | ison.'
			 inputSchema: (McpSchema
					  object: {
							  ('refs' -> (McpSchema array: McpSchema string)).
							  ('format' -> (McpSchema string: 'json (default) | ison')) }
					  required: #( 'refs' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  projectResult: (self methodSourcesFor: (args at: 'refs'))
							  format: (fmt value: args)) ]).

	aServer addTool: (McpTool
			 name: 'pharo_class_digest'
			 description:
			 'One-call class overview: definition, comment, superclasses, instance variables, protocol->selector map, and (optionally) method sources. Replaces class_source + a fan-out of method_source/protocol_names calls. Args: className (required); side (instance|class|both, default instance); includeSources (true = all selectors on the chosen side(s), or an array of selector names, default none). Optional format: json (default) | ison.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('side'
							   -> (McpSchema string: 'instance (default) | class | both')).
							  ('includeSources' -> (McpSchema array: McpSchema string)).
							  ('format' -> (McpSchema string: 'json (default) | ison')) }
					  required: #( 'className' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  projectResult: (self
									   classDigestFor: (args at: 'className')
									   side: (args at: 'side' ifAbsent: [ 'instance' ])
									   includeSources:
									   (args at: 'includeSources' ifAbsent: [ nil ]))
							  format: (fmt value: args)) ]).

	aServer addTool: (McpTool
			 name: 'pharo_change_impact'
			 description:
			 'What a change touches, in one cached pass: class references + subclasses, plus (when a selector is given) its senders + implementors. Replaces three separate scan tools. Each entry {count, lines}. Optional format: json (default) | ison.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> (McpSchema string:
								    'optional: also senders + implementors of this selector')).
							  ('format' -> (McpSchema string: 'json (default) | ison')) }
					  required: #( 'className' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  projectResult: (self
									   changeImpactOf: (args at: 'className')
									   selector: (args at: 'selector' ifAbsent: [ nil ]))
							  format: (fmt value: args)) ]).

	aServer addTool: (McpTool
			 name: 'pharo_run_tests'
			 description:
			 'Run the SUnit suite for a TestCase class, or every TestCase class in a package. Returns {classes, run, passed, failureCount, errorCount, failures[], errors[]} with failing tests as Class>>selector — a typed result instead of a parsed printString. Arg: name (a class or package name). Optional format: json (default) | ison.'
			 inputSchema: (McpSchema
					  object: {
							  ('name' -> McpSchema string).
							  ('format' -> (McpSchema string: 'json (default) | ison')) }
					  required: #( 'name' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  projectResult: (self runTestsFor: (args at: 'name'))
							  format: (fmt value: args)) ])
]

{ #category : 'tool registration' }
PharoMcpServer >> registerDocumentationToolsOn: aServer [

	"Tool 3: pharo_class_comment"
	aServer addTool: (McpTool
		name: 'pharo_class_comment'
		description: 'Return the class comment of the given class.'
		inputSchema: (McpSchema
			object: {('className' -> McpSchema string)}
			required: #('className'))
		handler: [:args |
			McpToolResult successText:
				(self classCommentOf: (args at: 'className'))]).

	"Tool 4: pharo_class_has_comment"
	aServer addTool: (McpTool
		name: 'pharo_class_has_comment'
		description: 'Answer true if the given class has a non-empty comment.'
		inputSchema: (McpSchema
			object: {('className' -> McpSchema string)}
			required: #('className'))
		handler: [:args |
			McpToolResult successText:
				(self classHasComment: (args at: 'className'))]).

]

{ #category : 'tool registration' }
PharoMcpServer >> registerIcebergTools2On: aServer [

	"IceRepository: modifiedPackages"
	aServer addTool: (McpTool
		name: 'pharo_ice_modified_packages'
		description: 'Answer the list of modified package names in the IceRepository.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: (self stringsAsLines: (repo modifiedPackages collect: [:p | p name]))]]).

	"IceRepository: packageNamed:"
	aServer addTool: (McpTool
		name: 'pharo_ice_package_named'
		description: 'Answer the IcePackage with the given name in the IceRepository, or an error if not found.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('packageName' -> McpSchema string)}
			required: #('repositoryName' 'packageName'))
		handler: [:args |
			| repo pkg |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					pkg := [repo packageNamed: (args at: 'packageName')] on: Error do: [ nil ].
					pkg
						ifNil: [ McpToolResult errorText: 'Package not found: ' , (args at: 'packageName') ]
						ifNotNil: [ McpToolResult successText: pkg printString ]]]).

	"IceRepository: hasIncomingCommits"
	aServer addTool: (McpTool
		name: 'pharo_ice_has_incoming'
		description: 'Answer true if the IceRepository has incoming commits from its remote.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: repo hasIncomingCommits printString]]).

	"IceRepository: hasOutgoingCommits"
	aServer addTool: (McpTool
		name: 'pharo_ice_has_outgoing'
		description: 'Answer true if the IceRepository has outgoing commits to its remote.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: repo hasOutgoingCommits printString]]).

	"IceRepository: loadedPackages"
	aServer addTool: (McpTool
		name: 'pharo_ice_loaded_packages'
		description: 'Answer the list of loaded package names in the IceRepository.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: (self stringsAsLines: (repo loadedPackages collect: [:p | p name]))]]).

	"IceRepository: isModified"
	aServer addTool: (McpTool
		name: 'pharo_ice_is_modified'
		description: 'Answer true if the IceRepository has uncommitted changes.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: repo isModified printString]]).

	"IceRepository: includesPackageNamed:"
	aServer addTool: (McpTool
		name: 'pharo_ice_includes_package'
		description: 'Answer true if the IceRepository includes a package with the given name.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('packageName' -> McpSchema string)}
			required: #('repositoryName' 'packageName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: (repo includesPackageNamed: (args at: 'packageName')) printString]])
]

{ #category : 'tool registration' }
PharoMcpServer >> registerIcebergTools3On: aServer [

	"IceRepository: push"
	aServer addTool: (McpTool
		name: 'pharo_ice_push'
		description: 'Push outgoing commits from the IceRepository to its remote. Returns the push result.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo push.
					McpToolResult successText: 'Pushed']]).

	"IceRepository: pull"
	aServer addTool: (McpTool
		name: 'pharo_ice_pull'
		description: 'Pull incoming commits from the remote into the IceRepository. Returns the pull result.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo pull.
					McpToolResult successText: 'Pulled']]).

	"IceRepository: remotes"
	aServer addTool: (McpTool
		name: 'pharo_ice_remotes'
		description: 'Answer the list of remote names in the IceRepository.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: (self stringsAsLines: (repo remotes collect: [:r | r name]))]]).

	"IceRepository: remoteBranchNames"
	aServer addTool: (McpTool
		name: 'pharo_ice_remote_branches'
		description: 'Answer the list of remote branch names in the IceRepository.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: (self stringsAsLines: repo remoteBranchNames)]]).

	"IceRepository: localBranchNames"
	aServer addTool: (McpTool
		name: 'pharo_ice_local_branches'
		description: 'Answer the list of local branch names in the IceRepository.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: (self stringsAsLines: repo localBranchNames)]]).

	"IceRepository: remoteNamed:"
	aServer addTool: (McpTool
		name: 'pharo_ice_remote_named'
		description: 'Answer the remote with the given name in the IceRepository. Returns the remote URL.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('remoteName' -> McpSchema string)}
			required: #('repositoryName' 'remoteName'))
		handler: [:args |
			| repo remote |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					remote := repo remoteNamed: (args at: 'remoteName') ifAbsent: [ nil ].
					remote
						ifNil: [ McpToolResult errorText: 'Remote not found: ' , (args at: 'remoteName') ]
						ifNotNil: [ McpToolResult successText: remote url ]]]).

	"IceRepository: discardChanges"
	aServer addTool: (McpTool
		name: 'pharo_ice_discard_changes'
		description: 'Discard all uncommitted changes in the IceRepository. Returns ok on success.'
		inputSchema: (McpSchema
			object: {('repositoryName' -> McpSchema string)}
			required: #('repositoryName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo discardChanges.
					McpToolResult successText: 'Changes discarded']]).

	"IceRepository: notifyPackageModified:"
	aServer addTool: (McpTool
		name: 'pharo_ice_notify_package_modified'
		description: 'Notify the IceRepository that the given package has been modified. Useful after external code changes.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('packageName' -> McpSchema string)}
			required: #('repositoryName' 'packageName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo notifyPackageModified: (args at: 'packageName').
					McpToolResult successText: 'Notified']])
]

{ #category : 'tool registration' }
PharoMcpServer >> registerIcebergToolsOn: aServer [

	"IceRepository: commitWithMessage:"
	aServer addTool: (McpTool
		name: 'pharo_ice_commit'
		description: 'Commit all changes in the IceRepository with the given message. Returns the commit short ID on success.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('message' -> McpSchema string)}
			required: #('repositoryName' 'message'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					| commit |
					commit := repo commitWithMessage: (args at: 'message').
					McpToolResult successText: commit id printString]]).

	"IceRepository: createBranch:"
	aServer addTool: (McpTool
		name: 'pharo_ice_create_branch'
		description: 'Create a new branch with the given name in the IceRepository. Returns the branch name on success.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('branchName' -> McpSchema string)}
			required: #('repositoryName' 'branchName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo createBranch: (args at: 'branchName').
					McpToolResult successText: (args at: 'branchName')]]).

	"IceRepository: checkoutBranch:"
	aServer addTool: (McpTool
		name: 'pharo_ice_checkout_branch'
		description: 'Checkout the given branch in the IceRepository. Returns the branch name on success.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('branchName' -> McpSchema string)}
			required: #('repositoryName' 'branchName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo checkoutBranch: (args at: 'branchName').
					McpToolResult successText: (args at: 'branchName')]]).

	"IceRepository: switchToBranchNamed:"
	aServer addTool: (McpTool
		name: 'pharo_ice_switch_branch'
		description: 'Switch the IceRepository to the given branch. Returns the branch name on success.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('branchName' -> McpSchema string)}
			required: #('repositoryName' 'branchName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo switchToBranchNamed: (args at: 'branchName').
					McpToolResult successText: (args at: 'branchName')]]).

	"IceRepository: hasLocalBranchNamed:"
	aServer addTool: (McpTool
		name: 'pharo_ice_has_local_branch'
		description: 'Answer true if the IceRepository has a local branch with the given name.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('branchName' -> McpSchema string)}
			required: #('repositoryName' 'branchName'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					McpToolResult successText: (repo hasLocalBranchNamed: (args at: 'branchName')) printString]]).

	"IceRepository: checkout:"
	aServer addTool: (McpTool
		name: 'pharo_ice_checkout'
		description: 'Checkout the given commitish (branch name, tag, or commit ID) in the IceRepository. Returns the commitish on success.'
		inputSchema: (McpSchema
			object: {(
				'repositoryName' -> McpSchema string).
				('commitish' -> McpSchema string)}
			required: #('repositoryName' 'commitish'))
		handler: [:args |
			| repo |
			repo := self iceRepositoryNamed: (args at: 'repositoryName').
			repo
				ifNil: [ McpToolResult errorText: 'Repository not found: ' , (args at: 'repositoryName') ]
				ifNotNil: [
					repo checkout: (args at: 'commitish').
					McpToolResult successText: (args at: 'commitish')]])
]

{ #category : 'tool registration' }
PharoMcpServer >> registerInstanceVariableToolsOn: aServer [
	"Register tools to add/remove instance variables (slots) on an existing class via
	 ShiftClassBuilder (fillFor: + install), preserving methods. Mirrors createClassNamed:..."

	aServer addTool: (McpTool
		name: 'pharo_add_instance_variable'
		description: 'Add a single instance variable (slot) to an existing class, preserving its methods. Returns the new slot list.'
		inputSchema: (McpSchema
			object: {
				('className' -> McpSchema string).
				('instanceVariable' -> (McpSchema string: 'Name of the instance variable to add')) }
			required: #('className' 'instanceVariable'))
		handler: [ :args |
			McpToolResult successText: (self
				addInstanceVariable: (args at: 'instanceVariable')
				in: (args at: 'className')) ]).

	aServer addTool: (McpTool
		name: 'pharo_remove_instance_variable'
		description: 'Remove a single instance variable (slot) from an existing class, preserving its methods. Returns the removed name and the new slot list.'
		inputSchema: (McpSchema
			object: {
				('className' -> McpSchema string).
				('instanceVariable' -> (McpSchema string: 'Name of the instance variable to remove')) }
			required: #('className' 'instanceVariable'))
		handler: [ :args |
			McpToolResult successText: (self
				removeInstanceVariable: (args at: 'instanceVariable')
				in: (args at: 'className')) ]).

	aServer addTool: (McpTool
		name: 'pharo_add_instance_variables'
		description: 'Add multiple instance variables (slots) to an existing class, preserving its methods. Names already present are skipped. Returns the new slot list.'
		inputSchema: (McpSchema
			object: {
				('className' -> McpSchema string).
				('instanceVariables' -> (McpSchema string: 'Comma or space-separated instance variable names to add')) }
			required: #('className' 'instanceVariables'))
		handler: [ :args |
			McpToolResult successText: (self
				addInstanceVariables: (args at: 'instanceVariables')
				in: (args at: 'className')) ]).

	aServer addTool: (McpTool
		name: 'pharo_remove_instance_variables'
		description: 'Remove multiple instance variables (slots) from an existing class, preserving its methods. Absent names are reported but ignored. Returns the new slot list.'
		inputSchema: (McpSchema
			object: {
				('className' -> McpSchema string).
				('instanceVariables' -> (McpSchema string: 'Comma or space-separated instance variable names to remove')) }
			required: #('className' 'instanceVariables'))
		handler: [ :args |
			McpToolResult successText: (self
				removeInstanceVariables: (args at: 'instanceVariables')
				in: (args at: 'className')) ]).
			
	aServer addTool: (McpTool
			 name: 'pharo_has_inst_var_named'
			 description: 'Answer true if the class hierarchy defines an instance variable with the given name.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('name' -> McpSchema string) }
					  required: #( 'className' 'name' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self
							  hasInstVarNamed: (args at: 'name')
							  in: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_all_inst_var_names'
			 description: 'Answer every instance variable name known to the class hierarchy.'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self allInstVarNamesOf: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_inst_var_names'
			 description:
			 'Answer the instance variable names declared locally on the class (not inherited).'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self instVarNamesOf: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_unreferenced_inst_vars'
			 description: 'Answer the slot names known to the class hierarchy that are not referenced by any method.'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args | McpToolResult successText: (self unreferencedInstVarsOf: (args at: 'className')) ]).
]

{ #category : 'tool registration' }
PharoMcpServer >> registerNewToolsOn: aServer [

	"Tool 1: pharo_class_side_source"
	aServer addTool: (McpTool
		name: 'pharo_class_side_source'
		description: 'Return the class definition and selector list for the class side (metaclass) of the given class.'
		inputSchema: (McpSchema
			object: {('className' -> McpSchema string)}
			required: #('className'))
		handler: [:args |
			McpToolResult successText:
				(self classSideSourceFor: (args at: 'className'))]).

	"Tool 2: pharo_class_side_method_source"
	aServer addTool: (McpTool
		name: 'pharo_class_side_method_source'
		description: 'Return the source of a single method on the class side (metaclass) of the given class.'
		inputSchema: (McpSchema
			object: {(
				'className' -> McpSchema string).
				('selector' -> McpSchema string)}
			required: #('className' 'selector'))
		handler: [:args |
			McpToolResult successText: (self
				methodSourceFor: (args at: 'className')
				selector: (args at: 'selector')
				classSide: true)]).

	"Tool 5: pharo_subclasses"
	aServer addTool: (McpTool
		name: 'pharo_subclasses'
		description:'Answer the subclass names of the given class. Set direct to true for only direct subclasses, false (default) for all subclasses.'
		inputSchema: (McpSchema
			object: {(
				'className' -> McpSchema string).
				('direct' -> (McpSchema boolean: 'true for direct subclasses only, false (default) for all subclasses'))}
			required: #('className'))
		handler: [:args |
			McpToolResult successText: (self
				subclassesOf: (args at: 'className')
				direct: (self booleanFrom: (args at: 'direct' ifAbsent: ['false']) default: false))]).

	"Tool 6: pharo_superclasses"
	aServer addTool: (McpTool
		name: 'pharo_superclasses'
		description: 'Answer the superclass names of the given class, from immediate superclass up to Object.'
		inputSchema: (McpSchema
			object: {('className' -> McpSchema string)}
			required: #('className'))
		handler: [:args |
			McpToolResult successText:
				(self superclassesOf: (args at: 'className'))]).

	"Tool 9: pharo_protocol_names"
	aServer addTool: (McpTool
		name: 'pharo_protocol_names'
		description: 'Answer the list of protocol (category) names for the given class. Set side to class for class-side protocols.'
		inputSchema: (McpSchema
			object: {(
				'className' -> McpSchema string).
				('side' -> (McpSchema enum: #( 'instance' 'class' )))}
			required: #('className'))
		handler: [:args |
			McpToolResult successText: (self
				protocolNamesOf: (args at: 'className')
				side: (args at: 'side' ifAbsent: ['instance']))]).

"	self registerIcebergToolsOn: aServer.
	self registerIcebergTools2On: aServer.
	self registerIcebergTools3On: aServer"
]

{ #category : 'accessing' }
PharoMcpServer >> registerResourcesOn: aServer [

	aServer addResource: (McpResource
			 uri: 'pharo://system/info'
			 name: 'Pharo System Info'
			 description: 'Pharo version and image identity'
			 mimeType: 'text/plain'
			 handler: [ { (McpContentItem text: self systemInfoString) } ]).

	aServer addResourceTemplate: (McpResourceTemplate
			 uriTemplate: 'pharo://class/{className}'
			 name: 'Class Source'
			 description: 'Definition and method list of a class'
			 mimeType: 'text/plain'
			 handler: [ :params |
					 { (McpContentItem text:
						  (self classSourceFor: (params at: 'className'))) } ]).

	aServer addResourceTemplate: (McpResourceTemplate
			 uriTemplate: 'pharo://method/{className}/{selector}'
			 name: 'Method Source'
			 description: 'Source code of a single method'
			 mimeType: 'text/plain'
			 handler: [ :params |
					 { (McpContentItem text: (self
							   methodSourceFor: (params at: 'className')
							   selector: (params at: 'selector'))) } ])
]

{ #category : 'tool registration' }
PharoMcpServer >> registerSlotAccessToolsOn: aServer [

	aServer addTool: (McpTool
			 name: 'pharo_has_slot'
			 description:
			 'Answer true if the class hierarchy defines a slot with the given name.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('name' -> McpSchema string) }
					  required: #( 'className' 'name' ))
			 handler: [ :args |
					 McpToolResult successText:
						 (self
							  hasSlotNamed: (args at: 'name')
							  in: (args at: 'className')) ]).
						
					
	aServer addTool: (McpTool
			 name: 'pharo_slot_names'
			 description:
			 'Answer the slot names declared locally on the class (not inherited).'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
				 McpToolResult successText:
					 (self slotNamesOf: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_all_slots'
			 description:
			 'Answer every slot visible in the class hierarchy, one per line, formatted as name=>(SlotClass).'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
				 McpToolResult successText:
					 (self allSlotsOf: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_local_slots'
			 description:
			 'Answer every slot declared locally on the class (not inherited), one per line, formatted as name=>(SlotClass).'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) }
					  required: #( 'className' ))
			 handler: [ :args |
				 McpToolResult successText:
					 (self localSlotsOf: (args at: 'className')) ]).
]

{ #category : 'tools' }
PharoMcpServer >> registerToolsOn: aServer [

	self registerBasicToolsOn: aServer.
	self registerXRefToolsOn: aServer.
	self registerInstanceVariableToolsOn: aServer.
	self registerNewToolsOn: aServer.
	self registerBatchToolsOn: aServer.
	self registerDevWorkflowToolsOn: aServer.
	self registerDevWorkflowTools2On: aServer.
	self registerDevWorkflowTools3On: aServer
]

{ #category : 'tool registration' }
PharoMcpServer >> registerUIToolsOn: aServer [

	aServer addTool: (McpTool
			 name: 'pharo_open_class_browser'
			 description:
			 'Open a System Browser on the given class in the running image.'
			 inputSchema: (McpSchema
					  object: { ('className'
						   ->
						   (McpSchema string: 'Fully-qualified class name, e.g. String')) }
					  required: #( 'className' ))
			 handler: [ :args |
					 | name class |
					 name := (args at: 'className') trimBoth.
					 class := self classNamed: name.
					 class
						 ifNil: [ McpToolResult errorText: 'Class not found: ' , name ]
						 ifNotNil: [
								 self deferToUi: [ Smalltalk tools browser openOnClass: class ].
								 McpToolResult successText:
									 'Browser requested for class ' , name ] ]).

	aServer addTool: (McpTool
			 name: 'pharo_open_method_browser'
			 description:
			 'Open a System Browser on the given method. Reference format: ClassName>>selector.'
			 inputSchema: (McpSchema
					  object: { ('reference'
						   ->
						   (McpSchema string:
							    'Method reference like String>>asUppercase')) }
					  required: #( 'reference' ))
			 handler: [ :args |
					 | ref parts class selector |
					 ref := (args at: 'reference') trimBoth.
					 parts := ref substrings: '>>'.
					 parts size = 2
						 ifFalse: [
								 McpToolResult errorText:
									 'Method reference must look like ClassName>>selector' ]
						 ifTrue: [
								 class := self classNamed: parts first.
								 class
									 ifNil: [
									 McpToolResult errorText: 'Class not found: ' , parts first ]
									 ifNotNil: [
											 selector := parts second trimBoth asSymbol.
											 (class includesSelector: selector)
												 ifFalse: [
												 McpToolResult errorText: 'Selector not found: ' , ref ]
												 ifTrue: [
														 self deferToUi: [
															 Smalltalk tools browser
																 openOnClass: class
																 selector: selector ].
														 McpToolResult successText:
															 'Browser requested for method ' , ref ] ] ] ]).
]

{ #category : 'tools' }
PharoMcpServer >> registerXRefToolsOn: aServer [
	"Cross-reference search tools. Each does a whole-image scan (memoised per query, flushed on any
	 method change) and accepts optional offset/limit paging — results can be thousands of lines, so the
	 default limit keeps responses small; pass limit:0-or-absent semantics via the paging helper."

	| pagingProps readOffset readLimit |
	pagingProps := {
		               ('offset'
		                -> (McpSchema integer: 'Result offset (default 0)')).
		               ('limit' -> (McpSchema integer:
			                 'Max results (default 200; omit via a large value for all)')) }.
	readOffset := [ :args | args at: 'offset' ifAbsent: [ 0 ] ].
	readLimit := [ :args | args at: 'limit' ifAbsent: [ 200 ] ].

	aServer addTool: (McpTool
			 name: 'pharo_class_references'
			 description:
			 'Answer every method in the image that refers to the given class by name or as a global binding. One method per line as Class>>selector, preceded by a # count header. Cached; paged via offset/limit (default limit 200).'
			 inputSchema: (McpSchema
					  object: { ('className' -> McpSchema string) } , pagingProps
					  required: #( 'className' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  allCallsOnClass: (args at: 'className')
							  offset: (readOffset value: args)
							  limit: (readLimit value: args)) ]).

	aServer addTool: (McpTool
			 name: 'pharo_method_senders'
			 description:
			 'Answer every method in the image that sends the given selector. One method per line as Class>>selector, preceded by a # count header. Cached; paged via offset/limit (default limit 200).'
			 inputSchema: (McpSchema
					  object: { ('selector' -> McpSchema string) } , pagingProps
					  required: #( 'selector' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  methodSendersOf: (args at: 'selector')
							  offset: (readOffset value: args)
							  limit: (readLimit value: args)) ]).

	aServer addTool: (McpTool
			 name: 'pharo_local_senders'
			 description:
			 'Answer every method in the given class hierarchy that sends the given selector. One method per line as Class>>selector, preceded by a # count header. Cached; paged via offset/limit (default limit 200).'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string) } , pagingProps
					  required: #( 'className' 'selector' ))
			 handler: [ :args |
					 McpToolResult successText: (self
							  localSendersOf: (args at: 'selector')
							  in: (args at: 'className')
							  offset: (readOffset value: args)
							  limit: (readLimit value: args)) ])
]

{ #category : 'helpers - slots' }
PharoMcpServer >> removeInstanceVariable: aName in: className [
	^ self removeInstanceVariables: { aName } in: className
]

{ #category : 'helpers - slots' }
PharoMcpServer >> removeInstanceVariables: nameList in: className [
	"Remove the given instance variables from className (ignoring absent names), preserving methods.
	 nameList may be a string (comma/space separated) or a collection. Answers a status string."
	| toRemove removed result |
	toRemove := (self normalizedNamesFrom: nameList) collect: [ :each | each asSymbol ].
	toRemove ifEmpty: [ ^ 'ERROR: no instance variable names provided' ].
	removed := OrderedCollection new.
	result := self
		updateSlotsInClassNamed: className
		with: [ :current |
			| set |
			set := current asOrderedCollection.
			toRemove do: [ :n |
				(set includes: n)
					ifTrue: [ set remove: n. removed add: n ]
					ifFalse: [ removed add: ('(absent) ' , n asString) ] ].
			set asArray ].
	result isString ifTrue: [ ^ result ].
	^ 'Removed from ' , className , ': ' , (String cr join: removed) , String cr , 'Current: ' , String cr , (String cr join: result)
]

{ #category : 'modification' }
PharoMcpServer >> removeMethod: aSelector from: aClassName [
	"Remove the named method from the given class. Returns 'removed' on success, 'not present' if the selector was not present, or 'ERROR: ...' on failure."

	| class selector |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	selector := aSelector trimBoth asSymbol.
	(class includesSelector: selector) ifFalse: [ ^ 'not present' ].
	class removeSelector: selector.
	^ 'removed'
]

{ #category : 'batch' }
PharoMcpServer >> runTestsFor: aName [
	"Run the SUnit suite for a TestCase class OR every TestCase class in a package named aName. Answers a
	 neutral result dict with totals and the failing/erroring selectors (as Class>>selector). Replaces the
	 hand-rolled 'X buildSuite run' evals with a typed result."

	| classes suites run passed failures errors |
	classes := OrderedCollection new.
	(self classNamed: aName) ifNotNil: [ :c |
		(c inheritsFrom: TestCase) ifTrue: [ classes add: c ] ].
	classes ifEmpty: [
			(PackageOrganizer default packageNamed: aName ifAbsent: [ nil ])
				ifNotNil: [ :p |
						classes addAll:
							((p definedClasses select: [ :c | c inheritsFrom: TestCase ])
								 reject: [ :c | c isAbstract ]) ] ].
	classes ifEmpty: [
			^ Dictionary new
				  at: 'error' put: 'no TestCase class or package named: ' , aName;
				  yourself ].
	run := passed := 0.
	failures := OrderedCollection new.
	errors := OrderedCollection new.
	classes do: [ :c |
			| r |
			r := c buildSuite run.
			run := run + r runCount.
			passed := passed + r passedCount.
			r failures do: [ :t | failures add: c name , '>>' , t selector ].
			r errors do: [ :t | errors add: c name , '>>' , t selector ] ].
	^ Dictionary new
		  at: 'classes' put: (classes collect: [ :c | c name ]) asArray;
		  at: 'run' put: run;
		  at: 'passed' put: passed;
		  at: 'failureCount' put: failures size;
		  at: 'errorCount' put: errors size;
		  at: 'failures' put: failures asSortedCollection asArray;
		  at: 'errors' put: errors asSortedCollection asArray;
		  yourself
]

{ #category : 'reflection' }
PharoMcpServer >> selectorsInProtocol: aProtocolName of: aClassName [
	"Answer a textual list of every selector in the given protocol across the class hierarchy."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: (class allSelectorsInProtocol: aProtocolName)
]

{ #category : 'caching' }
PharoMcpServer >> sendersCache [
	"Lazy per-server memo of expensive whole-image navigation scans (allSendersOf:, allCallsOn,
	 allLocalCallsOn:). Keyed by a small Array describing the query. Flushed wholesale whenever any
	 method is added/removed/changed in the image (see subscribeToSystemChanges)."

	^ sendersCache ifNil: [
			  self subscribeToSystemChanges.
			  sendersCache := Dictionary new ]
]

{ #category : 'accessing' }
PharoMcpServer >> server [

	^ server
]

{ #category : 'reflection' }
PharoMcpServer >> slotNamesOf: aClassName [
	"Answer a textual list of slot names defined locally on the class (not inherited)."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: class slotNames
]

{ #category : 'starting' }
PharoMcpServer >> start [
	self isRunning ifTrue: [ ^ self ].
	transport := McpHttpTransport new port: port; yourself.
	server := McpServer name: MCPConstants mcpServerName version: MCPConstants mcpServerVersion.
	server transport: transport.
	self registerToolsOn: server.
	self registerResourcesOn: server.
	server start.
	Transcript
		show: '[PharoMcpServer] MCP server listening on http://localhost:';
		show: port printString;
		show: '/mcp';
		cr.
	^ self
]

{ #category : 'starting' }
PharoMcpServer >> stop [

	server ifNotNil: [
			[ server stop ]
				on: Exception
				do: [ :ex |
						Transcript
							show: ex printString;
							cr ].
			server := nil ].
	transport := nil
]

{ #category : 'private - formatting' }
PharoMcpServer >> stringsAsLines: aCollection [
	"Answer a newline-joined list of strings, one per line."

	^ String cr join: aCollection asOrderedCollection
]

{ #category : 'helpers - hierarchy' }
PharoMcpServer >> subclassesOf: aClassName direct: directBoolean [
	| class |
	class := self classNamed: aClassName.
	class 
		ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: (directBoolean
		ifTrue: [ class subclasses collect: #name ]
		ifFalse: [ class allSubclasses collect: #name])
]

{ #category : 'caching' }
PharoMcpServer >> subscribeToSystemChanges [
	"Invalidate the senders cache on any method-level system change. One subscription per server
	 instance; SystemAnnouncer ignores a re-subscribe of the same receiver+selector so this is idempotent."

	SystemAnnouncer uniqueInstance weak
		when: MethodAdded send: #flushSendersCache to: self;
		when: MethodRemoved send: #flushSendersCache to: self;
		when: MethodModified send: #flushSendersCache to: self;
		when: ClassRemoved send: #flushSendersCache to: self
]

{ #category : 'helpers - hierarchy' }
PharoMcpServer >> superclassesOf: aClassName [
	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines: (class allSuperclasses collect: #name)
]

{ #category : 'starting' }
PharoMcpServer >> systemInfoString [

	^ String streamContents: [ :s |
			  s
				  nextPutAll: 'Pharo: ';
				  print: SystemVersion current;
				  cr.
			  s
				  nextPutAll: 'Packages loaded: ';
				  print: PackageOrganizer default packages size;
				  cr.
			  s
				  nextPutAll: 'Image: ';
				  nextPutAll: Smalltalk image imagePath;
				  cr ]
]

{ #category : 'starting' }
PharoMcpServer >> transport [

	^ transport
]

{ #category : 'private' }
PharoMcpServer >> unescapeSmalltalkSource: aString [
	"Replace common escape sequences with their actual characters.
	 LLMs often send literal backslash-r/t/n instead of actual CR/TAB/CR characters."
	| result |
	result := aString copyReplaceAll: '\r' with: String cr.
	result := result copyReplaceAll: '\t' with: String tab.
	result := result copyReplaceAll: '\n' with: String cr.
	^ result
]

{ #category : 'reflection' }
PharoMcpServer >> unreferencedInstVarsOf: aClassName [
	"Answer a textual list of slot names known to the class but not referenced by any method."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self stringsAsLines:
		  (class allUnreferencedInstanceVariables collect: [ :s | s name ])
]

{ #category : 'helpers - slots' }
PharoMcpServer >> updateSlotsInClassNamed: className with: aBlock [
	"Private - Reinstall className with its local slots replaced by (aBlock value: currentSlotNames),
	 preserving methods (ShiftClassBuilder fillFor: + install). Answers the new slot names array,
	 or an 'ERROR: ...' string on failure."
	| class builder |
	class := self classNamed: className.
	class ifNil: [ ^ 'ERROR: class not found: ' , className ].
	builder := ShiftClassBuilder new fillFor: class.
	builder slots: (aBlock value: (class slots collect: [ :s | s name ]) asArray).
	self mutateImageDuring: [ builder install ].
	^ ((self classNamed: className) slots collect: [ :s | s name ]) asArray
]

{ #category : 'dev workflow' }
PharoMcpServer >> imageInfo [
	"Answer lines describing this image: role, image file, Pharo version, MCP port and the state of every Iceberg repository. Lets an agent confirm which image it is attached to before editing."

	| stream |
	stream := WriteStream on: String new.
	stream
		nextPutAll: 'role=';
		nextPutAll: (Smalltalk os environment at: 'PHARO_MCP_ROLE' ifAbsent: [ 'unset' ]);
		cr;
		nextPutAll: 'image=';
		nextPutAll: Smalltalk image imageFile fullName;
		cr;
		nextPutAll: 'pharo=';
		nextPutAll: SystemVersion current asString;
		cr;
		nextPutAll: 'mcpPort=';
		print: port;
		cr.
	IceRepository registry do: [ :repo |
		stream nextPutAll: ([ | wc |
			 wc := repo workingCopy.
			 'repo=' , repo name , ' branch='
			 , (wc isDetached ifTrue: [ '(detached)' ] ifFalse: [ repo branch name ]) , ' head='
			 , repo headCommit shortId , ' modified=' , wc isModified printString ]
			 on: Error
			 do: [ :e | 'repo=' , repo name , ' ERROR: ' , e messageText asString ]);
			cr ].
	^ stream contents
]

{ #category : 'iceberg' }
PharoMcpServer >> iceDiffFor: aRepositoryName [
	"Answer one line per changed class or method between the image and the last commit of the repository: Addition, Removal or Modification, then Class>>selector. Use it before pharo_ice_commit to see image drift."

	| repo lines |
	repo := self iceRepositoryNamed: aRepositoryName.
	repo ifNil: [ ^ 'ERROR: repository not found: ' , aRepositoryName ].
	lines := OrderedCollection new.
	(self iceFullDiffFor: repo) tree allChildrenDo: [ :node | | op def |
		op := node value.
		(op respondsTo: #definition) ifTrue: [
			def := op definition.
			((op class name = #IceNoModification) not and: [
				 (def isKindOf: IceMethodDefinition) or: [ def isKindOf: IceClassDefinition ] ])
				ifTrue: [
					lines add: ((op class name allButFirst: 3) , ' ' , (def isMethodDefinition
								  ifTrue: [ node parent key asString , '>>' , node key asString ]
								  ifFalse: [ 'class ' , node key asString ])) ] ] ].
	^ lines isEmpty
		  ifTrue: [ 'no changes' ]
		  ifFalse: [ (lines size printString , ' changes' , String cr) , (self stringsAsLines: lines asSortedCollection) ]
]

{ #category : 'iceberg' }
PharoMcpServer >> iceRefresh: aRepositoryName [
	"Re-anchor the working copy of the repository to its head commit after the git CLI committed, pulled, rebased or switched branch outside the image (otherwise a commit raises IceWorkingCopyDesyncronized), then recompute the dirty packages. Does not load changed definitions into the image."

	| repo |
	repo := self iceRepositoryNamed: aRepositoryName.
	repo ifNil: [ ^ 'ERROR: repository not found: ' , aRepositoryName ].
	^ [ repo workingCopy adoptCommit: repo headCommit.
	  repo workingCopy forceCalculateDirtyPackages.
	  'refreshed ' , repo name , ' head=' , repo headCommit shortId , ' modified=' , repo workingCopy isModified printString ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'modification' }
PharoMcpServer >> removeClassNamed: aClassName force: forceBoolean [
	"Remove the class from the system. Unless forceBoolean, refuse when other methods reference it or it has subclasses, and answer what blocks the removal."

	| class refs subs |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	refs := ((SystemNavigation default allReferencesTo: class binding) reject: [ :m |
		         m methodClass == class or: [ m methodClass == class class ] ])
		        collect: [ :m | m methodClass name , '>>' , m selector ].
	subs := class subclasses collect: [ :c | c name ].
	(forceBoolean not and: [ refs notEmpty or: [ subs notEmpty ] ]) ifTrue: [
		^ 'ERROR: not removed. subclasses: ' , subs size printString , ' ' , (', ' join: (subs first: (subs size min: 10)))
		  , ' references: ' , refs size printString , ' ' , (', ' join: (refs asArray first: (refs size min: 20))) ].
	self mutateImageDuring: [ class removeFromSystem ].
	^ 'removed ' , aClassName
]

{ #category : 'modification' }
PharoMcpServer >> runRefactoring: aRefactoring [
	"Execute a refactoring with the Epicea monitor off. Answer 'ok', or an ERROR text (an MCP error result) with the
	 refactoring's own message. A refactoring WARNING (the engine asking for confirmation) is a refusal: nothing is applied."

	^ [ [ self mutateImageDuring: [ aRefactoring execute ].
	    'ok' ]
		    on: RBRefactoringWarning
		    do: [ :w | 'ERROR: refactoring warning, not applied: ' , w messageText asString ] ]
		  on: RBRefactoringError , Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'modification' }
PharoMcpServer >> renameClass: anOldName to: aNewName [
	"Rename a class and rewrite every reference to it in method sources."

	(self classNamed: anOldName) ifNil: [ ^ 'ERROR: class not found: ' , anOldName ].
	^ self runRefactoring: (ReRenameClassRefactoring rename: anOldName trimBoth asSymbol to: aNewName trimBoth asSymbol)
]

{ #category : 'modification' }
PharoMcpServer >> renameMethod: aSelector in: aClassName to: aNewSelector [

	^ self renameMethod: aSelector in: aClassName to: aNewSelector allImplementors: false
]

{ #category : 'modification' }
PharoMcpServer >> renameMethod: aSelector in: aClassName to: aNewSelector allImplementors: allBoolean [
	"Rename a method and rewrite its senders. Both selectors must have the same number of arguments. The Pharo refactoring renames every implementor of the selector in the image, so unless allBoolean this refuses when another class implements it, and lists them."

	| class old new others |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	old := aSelector trimBoth asSymbol.
	new := aNewSelector trimBoth asSymbol.
	old numArgs = new numArgs ifFalse: [ ^ 'ERROR: selectors must have the same number of arguments' ].
	(class includesSelector: old) ifFalse: [ ^ 'ERROR: selector not found: ' , aSelector ].
	others := (self implementorsOf: old) reject: [ :m | m methodClass == class ].
	(others notEmpty and: [ allBoolean not ]) ifTrue: [
		^ 'ERROR: not renamed. The refactoring renames EVERY implementor of ' , aSelector , ' and rewrites all senders; '
		  , others size printString , ' other implementors: ' , (', ' join: ((others first: (others size min: 15)) collect: [ :m | m methodClass name , '>>' , m selector ]))
		  , '. Pass allImplementors true to rename them all.' ].
	^ self runRefactoring: (ReRenameMethodRefactoring
			   renameMethod: old
			   in: class
			   to: new
			   permutation: (1 to: old numArgs) asArray)
]

{ #category : 'modification' }
PharoMcpServer >> renameInstanceVariable: anOldName to: aNewName in: aClassName [
	"Rename an instance variable and rewrite the methods that use it."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ self runRefactoring: (RBRenameInstanceVariableRefactoring
			   rename: anOldName trimBoth
			   to: aNewName trimBoth
			   in: class)
]

{ #category : 'modification' }
PharoMcpServer >> recategorizeMethod: aSelector in: aClassName protocol: aProtocolName classSide: classSideBoolean [
	"Move a method to another protocol of the same class."

	| behavior |
	behavior := self behaviorNamed: aClassName classSide: classSideBoolean.
	behavior ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	(behavior includesSelector: aSelector trimBoth asSymbol) ifFalse: [ ^ 'ERROR: selector not found: ' , aSelector ].
	self mutateImageDuring: [ behavior classify: aSelector trimBoth asSymbol under: aProtocolName trimBoth ].
	^ 'ok'
]

{ #category : 'modification' }
PharoMcpServer >> setCommentOf: aClassName to: aString [
	"Set the class comment."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	self mutateImageDuring: [ class comment: aString ].
	^ 'ok'
]

{ #category : 'modification' }
PharoMcpServer >> setSuperclassOf: aClassName to: aSuperclassName [
	"Reinstall the class under a new superclass, preserving its methods."

	| class superclass builder |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	superclass := self classNamed: aSuperclassName.
	superclass ifNil: [ ^ 'ERROR: class not found: ' , aSuperclassName ].
	builder := ShiftClassBuilder new fillFor: class.
	builder superclass: superclass.
	^ [ self mutateImageDuring: [ builder install ].
	  'ok: ' , aClassName , ' superclass is now ' , (self classNamed: aClassName) superclass name ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'modification' }
PharoMcpServer >> addClassVariables: aNameList to: aClassName [
	"Add class variables, skipping the ones already declared. Answers the class variable names."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ [ (self normalizedNamesFrom: aNameList) do: [ :n |
		  (class classVarNames includes: n asSymbol) ifFalse: [
			  self mutateImageDuring: [ class addClassVarNamed: n asSymbol ] ] ].
	  self stringsAsLines: class classVarNames asSortedCollection ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'modification' }
PharoMcpServer >> removeClassVariables: aNameList from: aClassName [
	"Remove class variables, refusing any that methods still reference. Answers the remaining class variable names."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	^ [ (self normalizedNamesFrom: aNameList) do: [ :n | | binding users |
		  (class classVarNames includes: n asSymbol) ifTrue: [
			  binding := class classVariableNamed: n asSymbol.
			  users := SystemNavigation default allReferencesTo: binding.
			  users ifNotEmpty: [
				  ^ 'ERROR: ' , n , ' is referenced by ' , users size printString , ' methods, first: ' , users first printString ].
			  self mutateImageDuring: [ class removeClassVarNamed: n asSymbol ] ] ].
	  self stringsAsLines: class classVarNames asSortedCollection ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'xref' }
PharoMcpServer >> instVarReferencesIn: aClassName named: aVariableName [
	"Answer the methods that read and write an instance variable, in the class and its subclasses, one per line as Class>>selector (read), (write) or (read write)."

	| class name lines |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	name := aVariableName trimBoth.
	(class allInstVarNames includes: name) ifFalse: [ ^ 'ERROR: no instance variable ' , name , ' in ' , aClassName ].
	lines := SortedCollection new.
	class withAllSubclasses do: [ :c | | readers writers |
		readers := c whichSelectorsRead: name.
		writers := c whichSelectorsWrite: name.
		(readers , writers) asSet do: [ :sel |
			lines add: c name , '>>' , sel , ' ('
				, ((readers includes: sel) ifTrue: [ 'read' ] ifFalse: [ '' ])
				, (((readers includes: sel) and: [ writers includes: sel ]) ifTrue: [ ' ' ] ifFalse: [ '' ])
				, ((writers includes: sel) ifTrue: [ 'write' ] ifFalse: [ '' ]) , ')' ] ].
	^ lines isEmpty
		  ifTrue: [ 'no references' ]
		  ifFalse: [ self stringsAsLines: lines ]
]

{ #category : 'xref' }
PharoMcpServer >> bindingReferencesIn: aClassName named: aName [
	"Answer the methods that reference a class variable, a pool variable or a global visible from the class, one per line as Class>>selector."

	| class binding refs |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	binding := class bindingOf: aName trimBoth asSymbol.
	binding ifNil: [ ^ 'ERROR: no class variable, pool variable or global ' , aName , ' visible from ' , aClassName ].
	refs := (SystemNavigation default allReferencesTo: binding) collect: [ :m | m methodClass name , '>>' , m selector ].
	^ refs isEmpty
		  ifTrue: [ 'no references' ]
		  ifFalse: [ self stringsAsLines: refs asSortedCollection ]
]

{ #category : 'tool registration' }
PharoMcpServer >> registerDevWorkflowToolsOn: aServer [
	"Tools for developing code through the image: identity, Iceberg drift and re-anchoring, refactorings, class shape edits and variable references."

	aServer addTool: (McpTool
			 name: 'pharo_image_info'
			 description: 'Answer the role (PHARO_MCP_ROLE), image file, Pharo version, MCP port and the branch, head commit and modified state of every Iceberg repository. Call it before editing to confirm which image you are attached to.'
			 inputSchema: (McpSchema object: {  } required: #(  ))
			 handler: [ :args | self toolResult: self imageInfo ]).

	aServer addTool: (McpTool
			 name: 'pharo_ice_diff'
			 description: 'List the classes and methods that differ between the image and the last commit of the repository, over every package (not only the ones Iceberg flags), as Addition, Removal or Modification Class>>selector. Exactly what pharo_ice_safe_commit would commit. Run it before every commit.'
			 inputSchema: (McpSchema
					  object: { ('repositoryName' -> McpSchema string) }
					  required: #( 'repositoryName' ))
			 handler: [ :args | self toolResult: (self iceDiffFor: (args at: 'repositoryName')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_ice_refresh'
			 description: 'Re-anchor the Iceberg working copy to the repository head after the git CLI committed, pulled, rebased or switched branch, and recompute the dirty packages. Does not load changed definitions into the image.'
			 inputSchema: (McpSchema
					  object: { ('repositoryName' -> McpSchema string) }
					  required: #( 'repositoryName' ))
			 handler: [ :args | self toolResult: (self iceRefresh: (args at: 'repositoryName')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_remove_class'
			 description: 'Remove a class. Refuses when other methods reference it or it has subclasses, unless force is true, and then lists what blocks the removal. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('force' -> (McpSchema boolean: 'true to remove despite references or subclasses (default false)')) }
					  required: #( 'className' ))
			 handler: [ :args |
				 self toolResult: (self
						  removeClassNamed: (args at: 'className')
						  force: (self booleanFrom: (args at: 'force' ifAbsent: [ 'false' ]) default: false)) ]).

	aServer addTool: (McpTool
			 name: 'pharo_rename_class'
			 description: 'Rename a class and rewrite every reference to it in method sources (Pharo refactoring engine). Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('newName' -> McpSchema string) }
					  required: #( 'className' 'newName' ))
			 handler: [ :args |
				 self toolResult: (self renameClass: (args at: 'className') to: (args at: 'newName')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_rename_method'
			 description: 'Rename a method and rewrite its senders (Pharo refactoring engine). Both selectors need the same number of arguments. The engine renames EVERY implementor of the selector in the image, so this refuses when another class implements it, unless allImplementors is true. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string).
							  ('newSelector' -> McpSchema string).
							  ('allImplementors' -> (McpSchema boolean: 'true to rename every implementor of the selector in the image (default false: refuse when other classes implement it)')) }
					  required: #( 'className' 'selector' 'newSelector' ))
			 handler: [ :args |
				 self toolResult: (self
						  renameMethod: (args at: 'selector')
						  in: (args at: 'className')
						  to: (args at: 'newSelector')
						  allImplementors: (self booleanFrom: (args at: 'allImplementors' ifAbsent: [ 'false' ]) default: false)) ]).

	aServer addTool: (McpTool
			 name: 'pharo_rename_instance_variable'
			 description: 'Rename an instance variable and rewrite the methods that use it (Pharo refactoring engine). Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('instanceVariable' -> McpSchema string).
							  ('newName' -> McpSchema string) }
					  required: #( 'className' 'instanceVariable' 'newName' ))
			 handler: [ :args |
				 self toolResult: (self
						  renameInstanceVariable: (args at: 'instanceVariable')
						  to: (args at: 'newName')
						  in: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_recategorize_method'
			 description: 'Move a method to another protocol of the same class. Optionally class side. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string).
							  ('protocol' -> McpSchema string).
							  ('side' -> (McpSchema enum: #( 'instance' 'class' ))) }
					  required: #( 'className' 'selector' 'protocol' ))
			 handler: [ :args |
				 self toolResult: (self
						  recategorizeMethod: (args at: 'selector')
						  in: (args at: 'className')
						  protocol: (args at: 'protocol')
						  classSide: (self classSideFrom: (args at: 'side' ifAbsent: [ nil ]))) ]).

	aServer addTool: (McpTool
			 name: 'pharo_set_class_comment'
			 description: 'Set the comment of a class. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('comment' -> McpSchema string) }
					  required: #( 'className' 'comment' ))
			 handler: [ :args |
				 self toolResult: (self setCommentOf: (args at: 'className') to: (args at: 'comment')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_set_superclass'
			 description: 'Reinstall a class under a new superclass, preserving its methods. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('superclassName' -> McpSchema string) }
					  required: #( 'className' 'superclassName' ))
			 handler: [ :args |
				 self toolResult: (self
						  setSuperclassOf: (args at: 'className')
						  to: (args at: 'superclassName')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_add_class_variables'
			 description: 'Add class variables to a class (comma or space separated). Names already present are skipped. Answers the class variable names. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('classVariables' -> McpSchema string) }
					  required: #( 'className' 'classVariables' ))
			 handler: [ :args |
				 self toolResult: (self
						  addClassVariables: (args at: 'classVariables')
						  to: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_remove_class_variables'
			 description: 'Remove class variables from a class (comma or space separated). Refuses a variable that methods still reference. Answers the remaining class variable names. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('classVariables' -> McpSchema string) }
					  required: #( 'className' 'classVariables' ))
			 handler: [ :args |
				 self toolResult: (self
						  removeClassVariables: (args at: 'classVariables')
						  from: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_inst_var_references'
			 description: 'Answer the methods that read and write an instance variable, in the class and its subclasses, one per line as Class>>selector (read), (write) or (read write).'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('instanceVariable' -> McpSchema string) }
					  required: #( 'className' 'instanceVariable' ))
			 handler: [ :args |
				 self toolResult: (self
						  instVarReferencesIn: (args at: 'className')
						  named: (args at: 'instanceVariable')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_binding_references'
			 description: 'Answer the methods that reference a class variable, a pool variable or a global visible from the class, one per line as Class>>selector.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('name' -> McpSchema string) }
					  required: #( 'className' 'name' ))
			 handler: [ :args |
				 self toolResult: (self
						  bindingReferencesIn: (args at: 'className')
						  named: (args at: 'name')) ])
]

{ #category : 'modification' }
PharoMcpServer >> moveMethod: aSelector from: aClassName to: aTargetName [
	"Copy a method (source and protocol) to another class and remove it from the original. Refuses when the target already defines the selector. Senders are not rewritten: the answer reports how many methods send the selector so the caller can check them."

	| source target selector method senders |
	source := self classNamed: aClassName.
	source ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	target := self classNamed: aTargetName.
	target ifNil: [ ^ 'ERROR: class not found: ' , aTargetName ].
	selector := aSelector trimBoth asSymbol.
	(source includesSelector: selector) ifFalse: [ ^ 'ERROR: selector not found: ' , aSelector ].
	(target includesSelector: selector) ifTrue: [ ^ 'ERROR: ' , aTargetName , ' already defines ' , aSelector ].
	method := source >> selector.
	^ [ self mutateImageDuring: [
		  target compile: method sourceCode classified: method protocolName.
		  source removeSelector: selector ].
	  senders := (SystemNavigation default allSendersOf: selector) size.
	  'ok: moved ' , aClassName , '>>' , aSelector , ' to ' , aTargetName , '. Methods sending ' , aSelector , ': ' , senders printString ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'modification' }
PharoMcpServer >> pullUpMethod: aSelector from: aClassName [
	"Move a method from a class to its superclass (Pharo refactoring engine)."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	(class includesSelector: aSelector trimBoth asSymbol) ifFalse: [ ^ 'ERROR: selector not found: ' , aSelector ].
	^ self runRefactoring: (RePullUpMethodRefactoring pullUp: { aSelector trimBoth asSymbol } from: class)
]

{ #category : 'modification' }
PharoMcpServer >> pushDownMethod: aSelector from: aClassName [
	"Move a method from a class down to its subclasses (Pharo refactoring engine). The engine refuses when the class is referenced somewhere in the image and is not abstract."

	| class |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	(class includesSelector: aSelector trimBoth asSymbol) ifFalse: [ ^ 'ERROR: selector not found: ' , aSelector ].
	^ self runRefactoring: (RBPushDownMethodRefactoring pushDown: { aSelector trimBoth asSymbol } from: class name)
]

{ #category : 'modification' }
PharoMcpServer >> addClassSideInstanceVariables: aNameList to: aClassName [
	"Add class-side instance variables, skipping the ones already declared. Answers the class-side instance variable names."

	| class meta existing |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	meta := class classSide.
	existing := meta instVarNames collect: #asString.
	^ [ self mutateImageDuring: [
		  meta instanceVariableNames: (' ' join: existing , ((self normalizedNamesFrom: aNameList) reject: [ :n | existing includes: n ])) ].
	  self stringsAsLines: class classSide instVarNames ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'modification' }
PharoMcpServer >> removeClassSideInstanceVariables: aNameList from: aClassName [
	"Remove class-side instance variables, refusing any that class-side methods still reference. Answers the remaining names."

	| class meta |
	class := self classNamed: aClassName.
	class ifNil: [ ^ 'ERROR: class not found: ' , aClassName ].
	meta := class classSide.
	^ [ | names |
	  names := self normalizedNamesFrom: aNameList.
	  names do: [ :n |
		  (meta instVarNames includes: n asSymbol) ifTrue: [
			  | users |
			  users := (meta whichSelectorsAccess: n).
			  users ifNotEmpty: [ ^ 'ERROR: ' , n , ' is used by class-side methods ' , (', ' join: users) ] ] ].
	  self mutateImageDuring: [
		  meta instanceVariableNames: (' ' join: ((meta instVarNames collect: #asString) reject: [ :n | names includes: n ])) ].
	  self stringsAsLines: class classSide instVarNames ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e messageText asString ]
]

{ #category : 'iceberg' }
PharoMcpServer >> iceLoad: aRepositoryName packages: aPackageList [

	^ self iceLoad: aRepositoryName packages: aPackageList overwrite: false
]

{ #category : 'tool registration' }
PharoMcpServer >> registerDevWorkflowTools2On: aServer [
	"More dev-workflow tools: method moves, pull up and push down, class-side instance variables, loading committed packages."

	aServer addTool: (McpTool
			 name: 'pharo_move_method'
			 description: 'Copy a method (source and protocol) to another class and remove it from the original. Refuses when the target defines the selector. Senders are not rewritten; the answer gives the number of methods that send the selector. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string).
							  ('targetClassName' -> McpSchema string) }
					  required: #( 'className' 'selector' 'targetClassName' ))
			 handler: [ :args |
				 self toolResult: (self
						  moveMethod: (args at: 'selector')
						  from: (args at: 'className')
						  to: (args at: 'targetClassName')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_pull_up_method'
			 description: 'Move a method from a class to its superclass (Pharo refactoring engine). Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string) }
					  required: #( 'className' 'selector' ))
			 handler: [ :args |
				 self toolResult: (self
						  pullUpMethod: (args at: 'selector')
						  from: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_push_down_method'
			 description: 'Move a method from a class down to its subclasses (Pharo refactoring engine). The engine refuses when the class is referenced somewhere in the image and is not abstract. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('selector' -> McpSchema string) }
					  required: #( 'className' 'selector' ))
			 handler: [ :args |
				 self toolResult: (self
						  pushDownMethod: (args at: 'selector')
						  from: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_add_class_side_instance_variables'
			 description: 'Add class-side instance variables to a class (comma or space separated). Names already present are skipped. Answers the class-side instance variable names. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('instanceVariables' -> McpSchema string) }
					  required: #( 'className' 'instanceVariables' ))
			 handler: [ :args |
				 self toolResult: (self
						  addClassSideInstanceVariables: (args at: 'instanceVariables')
						  to: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_remove_class_side_instance_variables'
			 description: 'Remove class-side instance variables from a class (comma or space separated). Refuses a variable that class-side methods still use. Answers the remaining names. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('className' -> McpSchema string).
							  ('instanceVariables' -> McpSchema string) }
					  required: #( 'className' 'instanceVariables' ))
			 handler: [ :args |
				 self toolResult: (self
						  removeClassSideInstanceVariables: (args at: 'instanceVariables')
						  from: (args at: 'className')) ]).

	aServer addTool: (McpTool
			 name: 'pharo_ice_load'
			 description: 'Load the committed definitions (head commit) of the named packages into the image, in the order given. Use after the git CLI changed the branch and pharo_ice_refresh re-anchored the working copy. Answers one line per package with loaded and failed counts. In a project whose packages register with each other at load time, loading one package alone can fail or hang: give the packages in dependency order. Changes the image with Epicea monitoring off, so there is no automatic undo record.'
			 inputSchema: (McpSchema
					  object: {
							  ('repositoryName' -> McpSchema string).
							  ('packages' -> (McpSchema string: 'Comma or space-separated package names, in load order')).
							  ('overwrite' -> (McpSchema boolean: 'true to replace in-image definitions that differ from the commit (default false: refuse and list them)')) }
					  required: #( 'repositoryName' 'packages' ))
			 handler: [ :args |
				 self toolResult: (self
						  iceLoad: (args at: 'repositoryName')
						  packages: (args at: 'packages')
						  overwrite: (self booleanFrom: (args at: 'overwrite' ifAbsent: [ false ]) default: false)) ])
]

{ #category : 'iceberg' }
PharoMcpServer >> iceSafeCommit: aRepositoryName message: aMessage [

	^ self iceSafeCommit: aRepositoryName message: aMessage branch: nil allowProtectedBranch: false
]

{ #category : 'tool registration' }
PharoMcpServer >> registerDevWorkflowTools3On: aServer [
	"A guarded Iceberg commit for the image-first loop. The general Iceberg tool groups stay unregistered."

	aServer addTool: (McpTool
			 name: 'pharo_ice_safe_commit'
			 description: 'Commit every difference between the image and the head commit (a full diff over every package; Iceberg writes the Tonel). You must name the branch: refuses when it is not the current branch, on dev, main, master or patch unless allowProtectedBranch is true, on a detached working copy, and when there is nothing to commit. Call pharo_ice_diff first: exactly what it lists is committed.'
			 inputSchema: (McpSchema
					  object: {
							  ('repositoryName' -> McpSchema string).
							  ('message' -> McpSchema string).
							  ('branch' -> (McpSchema string: 'The branch you mean to commit on; must be the current branch')).
							  ('allowProtectedBranch' -> (McpSchema boolean: 'true to allow a commit on dev, main, master or patch (default false)')) }
					  required: #( 'repositoryName' 'message' 'branch' ))
			 handler: [ :args |
				 self toolResult: (self
						  iceSafeCommit: (args at: 'repositoryName')
						  message: (args at: 'message')
						  branch: (args at: 'branch' ifAbsent: [ nil ])
						  allowProtectedBranch: (self booleanFrom: (args at: 'allowProtectedBranch' ifAbsent: [ false ]) default: false)) ])
]

{ #category : 'iceberg' }
PharoMcpServer >> iceFullDiffFor: aRepository [
	"The diff between the image and the head commit over EVERY package. IceRepository>>workingCopyDiff covers only the
	 packages Iceberg already flags as modified, so a class that is in git but never loaded into the image (no flag set) is
	 invisible to it, and so to a commit built from it (ir_dev #85). A full diff costs a few seconds on a large repository."

	^ IceDiff new
		  sourceVersion: aRepository workingCopy;
		  targetVersion: aRepository headCommit;
		  buildFull;
		  yourself
]

{ #category : 'iceberg' }
PharoMcpServer >> iceLoad: aRepositoryName packages: aPackageList overwrite: overwriteBoolean [
	"Load the head-commit definitions of the named packages into the image, in the order given, then recompute the dirty
	 packages. Use it after the git CLI changed the branch and pharo_ice_refresh re-anchored the working copy.
	 Refuses (and loads nothing) when a package is not in the repository or not in the head commit, and, unless
	 overwriteBoolean, when the image has definitions of those packages that differ from the commit, because the load
	 would replace them; it lists them. Answers one line per package; any failed definition makes the answer an error."

	| repo commit names problems changed lines anyFailed |
	repo := self iceRepositoryNamed: aRepositoryName.
	repo ifNil: [ ^ 'ERROR: repository not found: ' , aRepositoryName ].
	commit := repo headCommit.
	names := self normalizedNamesFrom: aPackageList.
	names isEmpty ifTrue: [ ^ 'ERROR: no package named' ].
	problems := OrderedCollection new.
	names do: [ :pn |
		(repo workingCopy packages anySatisfy: [ :p | p name = pn ])
			ifFalse: [ problems add: pn , ' is not a package of ' , aRepositoryName ]
			ifTrue: [
				(commit packages anySatisfy: [ :p | p name = pn ])
					ifFalse: [ problems add: pn , ' is not in commit ' , commit shortId ] ] ].
	problems ifNotEmpty: [ ^ 'ERROR: nothing loaded. ' , ('; ' join: problems) ].
	overwriteBoolean ifFalse: [
		changed := self modifiedDefinitionsIn: repo packages: names.
		changed ifNotEmpty: [
			^ 'ERROR: nothing loaded. ' , changed size printString , ' definitions in the image differ from commit ' , commit shortId
			  , ' and would be overwritten: ' , (', ' join: (changed first: (changed size min: 15)))
			  , '. Pass overwrite true to load anyway.' ] ].
	lines := OrderedCollection new.
	anyFailed := false.
	names do: [ :pn | | pkg snapshot failed count |
		pkg := repo workingCopy packages detect: [ :p | p name = pn ].
		snapshot := commit snapshotFor: pkg.
		snapshot definitions isEmpty
			ifTrue: [ anyFailed := true. lines add: pn , ': FAILED, the commit snapshot is empty' ]
			ifFalse: [
				failed := OrderedCollection new.
				count := 0.
				snapshot definitions do: [ :def |
					[ self mutateImageDuring: [ def load ].
					  count := count + 1 ]
						on: Error
						do: [ :e | failed add: def printString , ' ' , e messageText asString ] ].
				failed ifNotEmpty: [ anyFailed := true ].
				lines add: pn , ': loaded ' , count printString , ', failed ' , failed size printString
					, (failed isEmpty ifTrue: [ '' ] ifFalse: [ ' ' , (failed first: (failed size min: 5)) printString ]) ] ].
	repo workingCopy forceCalculateDirtyPackages.
	^ (anyFailed ifTrue: [ 'ERROR: load incomplete' , String cr ] ifFalse: [ '' ]) , (self stringsAsLines: lines)
]

{ #category : 'iceberg' }
PharoMcpServer >> modifiedDefinitionsIn: aRepository packages: packageNames [
	"Class>>selector (or 'class X') of every definition of the named packages that exists both in the image and in the head
	 commit with different source: what loading the commit would overwrite. Additions and removals are not overwrites."

	| result |
	result := OrderedCollection new.
	(self iceFullDiffFor: aRepository) tree allChildrenDo: [ :node | | op def pkgNode |
		op := node value.
		((op respondsTo: #definition) and: [ op class name = #IceModification ]) ifTrue: [
			def := op definition.
			(def isMethodDefinition or: [ def isClassDefinition ]) ifTrue: [
				pkgNode := node.
				[ pkgNode notNil and: [ (pkgNode value respondsTo: #definition) not or: [ pkgNode value definition isPackageDefinition not ] ] ]
					whileTrue: [ pkgNode := pkgNode parent ].
				(pkgNode notNil and: [ packageNames includes: pkgNode key asString ]) ifTrue: [
					result add: (def isMethodDefinition
						 ifTrue: [ node parent key asString , '>>' , node key asString ]
						 ifFalse: [ 'class ' , node key asString ]) ] ] ] ].
	^ result asArray
]

{ #category : 'iceberg' }
PharoMcpServer >> protectedBranchNames [
	"Branches pharo_ice_safe_commit refuses unless allowProtectedBranch is true: integration and release branches."

	^ #( 'dev' 'main' 'master' 'patch' )
]

{ #category : 'iceberg' }
PharoMcpServer >> iceSafeCommit: aRepositoryName message: aMessage branch: aBranchName allowProtectedBranch: allowBoolean [
	"Commit every difference between the image and the head commit (a full diff over every package: exactly what
	 pharo_ice_diff lists, and the count reported is the count committed). The caller must name the branch it means to
	 commit on: refuses when that is not the current branch, on a protected branch (#protectedBranchNames) unless
	 allowBoolean, on a detached working copy, with an empty message and when there is nothing to commit. Every refusal is
	 an ERROR answer (an MCP error result)."

	| repo branchName diff count commit |
	repo := self iceRepositoryNamed: aRepositoryName.
	repo ifNil: [ ^ 'ERROR: repository not found: ' , aRepositoryName ].
	(aMessage isNil or: [ aMessage trimBoth isEmpty ]) ifTrue: [ ^ 'ERROR: empty commit message' ].
	repo workingCopy isDetached ifTrue: [ ^ 'ERROR: detached working copy; run pharo_ice_refresh first' ].
	branchName := repo branch name.
	(aBranchName isNil or: [ aBranchName trimBoth isEmpty ]) ifTrue: [
		^ 'ERROR: name the branch to commit on (the current branch is ' , branchName , ')' ].
	aBranchName trimBoth = branchName ifFalse: [
		^ 'ERROR: the current branch is ' , branchName , ', not ' , aBranchName trimBoth , '; nothing committed' ].
	((self protectedBranchNames includes: branchName) and: [ allowBoolean not ]) ifTrue: [
		^ 'ERROR: refusing to commit on ' , branchName
		  , ' (protected); create a feature branch with the git CLI and pharo_ice_refresh, or pass allowProtectedBranch true' ].
	^ [ diff := self iceFullDiffFor: repo.
	  count := 0.
	  diff tree allChildrenDo: [ :node |
		  ((node value respondsTo: #definition) and: [
			   node value class name ~= #IceNoModification and: [
				   node value definition isMethodDefinition or: [ node value definition isClassDefinition ] ] ])
			  ifTrue: [ count := count + 1 ] ].
	  count = 0
		  ifTrue: [ 'ERROR: nothing to commit' ]
		  ifFalse: [
			  commit := repo workingCopy commitChanges: diff withMessage: aMessage.
			  'committed ' , commit shortId , ' on ' , branchName , ' (' , count printString , ' changed definitions)' ] ]
		  on: Error
		  do: [ :e | 'ERROR: ' , e class name , ' ' , e messageText asString ]
]

{ #category : 'tool registration' }
PharoMcpServer >> toolResult: aString [
	"The MCP result for a dev-workflow tool's answer: an error result (isError true) when the answer starts with ERROR,
	 so clients, retries and telemetry can tell a failure or a refusal from a success."

	^ (aString isString and: [ aString beginsWith: 'ERROR' ])
		  ifTrue: [ McpToolResult errorText: aString ]
		  ifFalse: [ McpToolResult successText: aString asString ]
]

{ #category : 'private' }
PharoMcpServer >> classSideFrom: anObject [
	"The side argument of a tool: true for 'class', false for 'instance' or when absent. A Boolean is taken as is."

	anObject ifNil: [ ^ false ].
	(anObject isKindOf: Boolean) ifTrue: [ ^ anObject ].
	^ anObject asString trimBoth asLowercase = 'class'
]
