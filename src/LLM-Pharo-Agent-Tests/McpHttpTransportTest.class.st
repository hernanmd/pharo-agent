"
Tests of the HTTP transport's replies (MCP Streamable HTTP): a POST that carries a request gets 200 with the JSON-RPC response,
a POST that carries only a notification gets 202 Accepted with no body, other HTTP methods get 405 with Allow: POST.
Most tests run the real McpServer behind the transport; McpHttpTransportWithoutSocket keeps them off the network.
"
Class {
	#name : 'McpHttpTransportTest',
	#superclass : 'TestCase',
	#instVars : [
		'transport',
		'server'
	],
	#category : 'LLM-Pharo-Agent-Tests',
	#package : 'LLM-Pharo-Agent-Tests'
}

{ #category : 'private' }
McpHttpTransportTest >> post: aBodyString [

	^ transport handleRequest: ((ZnRequest post: 'http://localhost/mcp')
			   entity: (ZnEntity with: aBodyString type: ZnMimeType applicationJson);
			   yourself)
]

{ #category : 'private' }
McpHttpTransportTest >> request: aMethod accept: anAcceptString [

	| request |
	request := ZnRequest method: aMethod url: 'http://localhost/mcp'.
	anAcceptString ifNotNil: [ request headers at: 'Accept' put: anAcceptString ].
	^ transport handleRequest: request
]

{ #category : 'running' }
McpHttpTransportTest >> setUp [
	"The real MCP server, started on a transport that dispatches requests without opening a socket."

	super setUp.
	transport := McpHttpTransportWithoutSocket port: 0 path: '/mcp'.
	server := McpServer name: 'test' version: '0'.
	server transport: transport.
	server start
]

{ #category : 'running' }
McpHttpTransportTest >> tearDown [

	server ifNotNil: [ server stop ].
	super tearDown
]

{ #category : 'tests' }
McpHttpTransportTest >> testANotificationIsAcceptedWithNoBody [
	"The real server stays silent on notifications/initialized, so the transport answers 202 with no body (review of PR #3, 1)."

	| response |
	response := self post: '{"jsonrpc":"2.0","method":"notifications/initialized"}'.
	self assert: response code equals: 202.
	self deny: response hasEntity.
	self assert: response contentLength equals: 0
]

{ #category : 'tests' }
McpHttpTransportTest >> testARequestGetsItsResponse [

	| response json |
	response := self post: '{"jsonrpc":"2.0","id":7,"method":"ping"}'.
	self assert: response code equals: 200.
	self assert: response contentType equals: ZnMimeType applicationJson.
	json := STONJSON fromString: response entity string.
	self assert: (json at: 'id') equals: 7.
	self assert: (json includesKey: 'result')
]

{ #category : 'tests' }
McpHttpTransportTest >> testAStandInHandlerIsClassifiedByItsJson [
	"A stand-in handler that tells a request from a notification by parsing the body, as McpJSONRPCMessage does, not by
	 searching the text (review of PR #3, 2): a notification whose text mentions an id is still a notification."

	| standIn response |
	standIn := McpHttpTransport port: 0 path: '/mcp'.
	standIn messageHandler: [ :body |
		((STONJSON fromString: body) includesKey: 'id') ifTrue: [
			standIn sendMessage: '{"jsonrpc":"2.0","id":1,"result":{}}' ] ].
	transport := standIn.
	response := self post: '{"jsonrpc":"2.0","method":"notifications/message","params":{"text":"\"id\" is not a key here"}}'.
	self assert: response code equals: 202.
	response := self post: '{"jsonrpc":"2.0","id":1,"method":"ping"}'.
	self assert: response code equals: 200
]

{ #category : 'tests' }
McpHttpTransportTest >> testAnEventStreamGetIsNotAllowedAndAPlainGetGetsTheStatus [
	"This transport has no server-initiated SSE stream: a GET asking for one gets 405; a plain GET (a browser, a health check)
	 gets a small JSON status document."

	| response |
	response := self request: #GET accept: 'text/event-stream'.
	self assert: response code equals: 405.
	self assert: (response headers at: 'Allow') equals: 'POST'.
	response := self request: #GET accept: nil.
	self assert: response code equals: 200.
	self assert: ((STONJSON fromString: response entity string) at: 'status') equals: 'ok'
]

{ #category : 'tests' }
McpHttpTransportTest >> testInvalidJsonGetsAParseErrorResponse [
	"Current behaviour, pinned: the server answers a body that is not JSON with a JSON-RPC parse error (code -32700) and HTTP 200."

	| response json |
	response := self post: '{not json'.
	self assert: response code equals: 200.
	json := STONJSON fromString: response entity string.
	self assert: ((json at: 'error') at: 'code') equals: MCPConstants errorCodeParseError
]

{ #category : 'tests' }
McpHttpTransportTest >> testOtherHttpMethodsAreNotAllowed [

	#( #PUT #DELETE #PATCH ) do: [ :method |
		| response |
		response := self request: method accept: nil.
		self assert: response code equals: 405.
		self assert: (response headers at: 'Allow') equals: 'POST' ]
]

{ #category : 'tests' }
McpHttpTransportTest >> testAnotherPathIsNotFound [

	self assert: (transport handleRequest: (ZnRequest post: 'http://localhost/other')) code equals: 404
]
