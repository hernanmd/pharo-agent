"
A McpHttpTransport that never opens a socket: start and stop only flip its running flag. McpHttpTransportTest drives
handleRequest: directly, so the real McpServer can sit behind the transport without a port.
"
Class {
	#name : 'McpHttpTransportWithoutSocket',
	#superclass : 'McpHttpTransport',
	#category : 'LLM-Pharo-Agent-Tests',
	#package : 'LLM-Pharo-Agent-Tests'
}

{ #category : 'operations' }
McpHttpTransportWithoutSocket >> start [

	running := true
]

{ #category : 'operations' }
McpHttpTransportWithoutSocket >> stop [

	running := false
]
