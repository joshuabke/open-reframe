// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

struct ProblemScreen<Buttons: View>: View {
    let problem: Problem
    @ViewBuilder let buttons: Buttons

    var body: some View {
        Page { _ in
            VStack(alignment: .leading, spacing: 14) {
                Title("\(problem.title)")
                Text(verbatim: problem.reason).lettering(.body)
                Text(verbatim: problem.help).lettering(.body).foregroundStyle(.muted)
            }
            .padding(.top, 60 - 18)
        } bottom: {
            buttons
        }
    }
}
