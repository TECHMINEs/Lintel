import Foundation
import Testing
@testable import LintelCore

@Suite struct MoneyTests {
    func rs(_ s: String) -> Money { Money.parse(s)! }

    @Test func quantityTimesRateIsTheAmount() throws {
        // Two timber doors, and one aluminium slider from another supplier at its own price.
        let lines = [QuoteSum.Line(id: "D3", quantity: 2, rate: .amount(rs("8,340.00"))), .init(id: "SD1", quantity: 1, rate: .amount(rs("12,650")))]
        let q = try #require(QuoteSum(lines, taxPercent: 0))
        #expect(q.lines.map(\.amount) == [rs("16680"), rs("12650")])
        #expect(q.goods == rs("29330") && q.payable == rs("29330") && q.isComplete)
    }

    @Test func discountComesOffBeforeTax() throws {
        let lines = [QuoteSum.Line(id: "D3", quantity: 2, rate: .amount(rs("8340"))), .init(id: "SD1", quantity: 1, rate: .amount(rs("12650")))]
        for rounding in TaxRounding.allCases {
            let q = try #require(QuoteSum(lines, discountPercent: 5, taxPercent: 18, rounding: rounding))
            #expect(q.discount == rs("1466.50") && q.net == rs("27863.50") && q.tax == rs("5015.43") && q.payable == rs("32878.93"))
            #expect(q.payable.text() == "₹32,878.93")
            #expect(q.payable.words == "Thirty two thousand eight hundred and seventy eight rupees and ninety three paise only")
        }
    }

    @Test func roundingEachLineAndRoundingTheTotalCanDiffer() throws {
        let lines = [QuoteSum.Line(id: "a", quantity: 1, rate: .amount(rs("0.05"))), .init(id: "b", quantity: 1, rate: .amount(rs("0.05")))]
        #expect(try #require(QuoteSum(lines, taxPercent: 10, rounding: .line)).tax == rs("0.02"))
        #expect(try #require(QuoteSum(lines, taxPercent: 10, rounding: .invoice)).tax == rs("0.01"))
    }

    @Test func aMissingPriceIsNeitherZeroNorFree() throws {
        let timber = QuoteSum.Line(id: "D3", quantity: 2, rate: .amount(rs("8340")))
        let q = try #require(QuoteSum([timber, .init(id: "SD1", quantity: 1, rate: .missing("Ask the supplier"))], taxPercent: 18))
        #expect(!q.isComplete && q.missing.map(\.id) == ["SD1"] && q.goods == rs("16680"))
        let free = try #require(QuoteSum([timber, .init(id: "SD1", quantity: 1, rate: .free)], taxPercent: 18))
        #expect(free.isComplete && free.goods == rs("16680"))
        #expect(try #require(QuoteSum([], taxPercent: 18)).isComplete == false)
    }

    @Test func impossiblePercentagesAreRefused() {
        let l = [QuoteSum.Line(id: "a", quantity: 1, rate: .amount(rs("100")))]
        for bad in [Decimal(-1), Decimal(100.5), Decimal.nan] {
            #expect(QuoteSum(l, discountPercent: bad, taxPercent: 18) == nil)
            #expect(QuoteSum(l, taxPercent: bad) == nil)
        }
        #expect(QuoteSum([.init(id: "a", quantity: -1, rate: .free)], taxPercent: 0) == nil)
        #expect(QuoteSum(l, discountPercent: 100, taxPercent: 18)?.payable == .zero)
    }

    @Test(arguments: [
        ("0", "₹0.00", "Zero rupees only"), ("1", "₹1.00", "One rupee only"), ("0.01", "₹0.01", "One paisa only"), ("99999.99", "₹99,999.99", "Ninety nine thousand nine hundred and ninety nine rupees and ninety nine paise only"),
        ("100000", "₹1,00,000.00", "One lakh rupees only"), ("9999999.99", "₹99,99,999.99", "Ninety nine lakh ninety nine thousand nine hundred and ninety nine rupees and ninety nine paise only"),
        ("10000000", "₹1,00,00,000.00", "One crore rupees only"), ("1.05", "₹1.05", "One rupee and five paise only"),
    ]) func figuresAndWords(v: String, figures: String, words: String) {
        #expect(rs(v).text() == figures && rs(v).words == words)
    }

    @Test func typedAmounts() {
        #expect(Money.parse("₹ 1,23,405.5") == Money(paise: 1_23_405_50) && Money.parse(" 8340 ") == Money(paise: 834_000))
        for bad in ["", "abc", "-5", "1.234", "1e5", "12 000", "٣٤", "8340/-", "99999999999999"] { #expect(Money.parse(bad) == nil, "\(bad)") }
        #expect(Money(rupees: Decimal(string: "0.995")!)?.paise == 100)      // carries into the next rupee
        #expect(Money(rupees: .nan) == nil && Money(rupees: 1e14) == nil)
    }

    /// Checked against whole-number arithmetic done a different way.
    @Test func randomQuotesReconcile() throws {
        var seed: UInt64 = 2026
        func next(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % n }
        for _ in 0..<400 {
            let lines = (0..<(1 + next(9))).map { QuoteSum.Line(id: "\($0)", quantity: next(40), rate: .amount(Money(paise: Int64(next(5_000_000))))) }
            let off = next(101), tax = next(29)
            for rounding in TaxRounding.allCases {
                let q = try #require(QuoteSum(lines, discountPercent: Decimal(off), taxPercent: Decimal(tax), rounding: rounding))
                let goods = lines.reduce(0) { $0 + Int($1.rate.known!.paise) * $1.quantity }, cut = (goods * off * 2 + 100) / 200
                #expect(q.goods.paise == Int64(goods) && q.discount.paise == Int64(cut) && q.net.paise == Int64(goods - cut))
                #expect(q.payable == q.net + q.tax)
                if rounding == .invoice { #expect(q.tax.paise == Int64(((goods - cut) * tax * 2 + 100) / 200)) }
                else { #expect(abs(q.tax.paise - Int64(((goods - cut) * tax * 2 + 100) / 200)) <= Int64(lines.count), "seed gives \(lines)") }
                #expect(QuoteSum.share(q.discount, over: lines.compactMap(\.amount)).reduce(.zero, +) == q.discount)
            }
        }
    }
}
