import CoreGraphics
import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent marks")
struct AgentMarkShapeTests {
    @Test("A mark fills the frame it is given, so its artwork is normalized to the frame")
    func fillsItsFrame() {
        let box = AgentMarkShape(mark: .xAI).path(in: CGRect(x: 0, y: 0, width: 100, height: 110)).boundingRect
        #expect(abs(box.minX) < 0.001)
        #expect(abs(box.minY) < 0.001)
        #expect(abs(box.width - 100) < 0.001)
        #expect(abs(box.height - 110) < 0.001)
    }

    @Test("The xAI mark is drawn square, as its Grok artwork is")
    func xAIAspect() {
        #expect(abs(AgentMarkShape.width(for: .xAI, height: 100) - 100) < 0.001)
    }

    @Test("A mark is drawn, not empty")
    func notEmpty() {
        for mark in AgentMark.allCases {
            let box = AgentMarkShape(mark: mark).path(in: CGRect(x: 0, y: 0, width: 40, height: 44)).boundingRect
            #expect(!box.isEmpty)
            #expect(abs(box.width - 40) < 0.01)
            #expect(abs(box.height - 44) < 0.01)
        }
    }
}
