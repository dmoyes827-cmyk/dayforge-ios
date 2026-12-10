import SwiftUI
import UIKit

enum InvoicePDF {
    /// Renders an invoice to a PDF file in the temporary directory and returns its URL.
    @MainActor
    static func render(_ invoice: Invoice, businessName: String, businessDetails: String, template: InvoiceTemplate) throws -> URL {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: UIGraphicsPDFRendererFormat())
        let accent: UIColor
        switch template {
        case .classic: accent = UIColor(white: 0.1, alpha: 1)
        case .modern: accent = UIColor(red: 1, green: 0.416, blue: 0.1, alpha: 1)
        case .bold: accent = UIColor(red: 0.42, green: 0.3, blue: 1, alpha: 1)
        case .minimal: accent = UIColor(white: 0.45, alpha: 1)
        }

        let money: (Double) -> String = { $0.formatted(.currency(code: invoice.currencyCode)) }
        let titleFont = UIFont.systemFont(ofSize: template == .bold ? 40 : 30, weight: .heavy)
        let body = UIFont.systemFont(ofSize: 12)
        let bold = UIFont.systemFont(ofSize: 12, weight: .semibold)

        let data = renderer.pdfData { context in
            context.beginPage()
            if template == .bold || template == .modern {
                accent.setFill()
                UIRectFill(CGRect(x: 0, y: 0, width: pageRect.width, height: template == .bold ? 12 : 6))
            }
            func draw(_ text: String, at point: CGPoint, font: UIFont, color: UIColor = .black, width: CGFloat = 300, align: NSTextAlignment = .left) {
                let style = NSMutableParagraphStyle()
                style.alignment = align
                (text as NSString).draw(in: CGRect(x: point.x, y: point.y, width: width, height: 200),
                                        withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            }

            draw("INVOICE", at: CGPoint(x: 48, y: 48), font: titleFont, color: accent)
            draw(businessName.isEmpty ? "Your Business" : businessName, at: CGPoint(x: 312, y: 52), font: bold, width: 252, align: .right)
            draw(businessDetails, at: CGPoint(x: 312, y: 70), font: body, color: .darkGray, width: 252, align: .right)

            draw("Invoice #", at: CGPoint(x: 48, y: 130), font: body, color: .gray)
            draw(invoice.number, at: CGPoint(x: 48, y: 146), font: bold)
            draw("Billed to", at: CGPoint(x: 200, y: 130), font: body, color: .gray)
            draw(invoice.clientName, at: CGPoint(x: 200, y: 146), font: bold)
            draw("Issued", at: CGPoint(x: 380, y: 130), font: body, color: .gray)
            draw(invoice.issueDate.formatted(date: .abbreviated, time: .omitted), at: CGPoint(x: 380, y: 146), font: bold, width: 120)
            draw("Due", at: CGPoint(x: 480, y: 130), font: body, color: .gray)
            draw(invoice.dueDate.formatted(date: .abbreviated, time: .omitted), at: CGPoint(x: 480, y: 146), font: bold, width: 100)

            var y: CGFloat = 200
            accent.withAlphaComponent(0.12).setFill()
            UIRectFill(CGRect(x: 48, y: y - 6, width: 516, height: 24))
            draw("Description", at: CGPoint(x: 56, y: y), font: bold)
            draw("Qty", at: CGPoint(x: 330, y: y), font: bold, width: 40, align: .right)
            draw("Price", at: CGPoint(x: 380, y: y), font: bold, width: 80, align: .right)
            draw("Amount", at: CGPoint(x: 470, y: y), font: bold, width: 86, align: .right)
            y += 30

            for line in invoice.lines {
                if y > 680 { context.beginPage(); y = 60 }
                draw(line.details, at: CGPoint(x: 56, y: y), font: body, width: 260)
                draw(line.quantity.formatted(), at: CGPoint(x: 330, y: y), font: body, width: 40, align: .right)
                draw(money(line.unitPrice), at: CGPoint(x: 380, y: y), font: body, width: 80, align: .right)
                draw(money(line.amount), at: CGPoint(x: 470, y: y), font: body, width: 86, align: .right)
                y += 22
            }

            y += 16
            draw("Subtotal", at: CGPoint(x: 380, y: y), font: body, width: 80, align: .right)
            draw(money(invoice.subtotal), at: CGPoint(x: 470, y: y), font: body, width: 86, align: .right)
            y += 20
            if invoice.taxRatePercent > 0 {
                draw("Tax (\(invoice.taxRatePercent.formatted())%)", at: CGPoint(x: 360, y: y), font: body, width: 100, align: .right)
                draw(money(invoice.tax), at: CGPoint(x: 470, y: y), font: body, width: 86, align: .right)
                y += 20
            }
            draw("Total", at: CGPoint(x: 380, y: y), font: bold, color: accent, width: 80, align: .right)
            draw(money(invoice.total), at: CGPoint(x: 440, y: y), font: UIFont.systemFont(ofSize: 16, weight: .heavy), color: accent, width: 116, align: .right)

            if !invoice.notes.isEmpty {
                draw("Notes", at: CGPoint(x: 48, y: y + 50), font: bold)
                draw(invoice.notes, at: CGPoint(x: 48, y: y + 68), font: body, color: .darkGray, width: 400)
            }
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(invoice.number).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }
}
