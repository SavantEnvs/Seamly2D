// libFuzzer harness for the vendored qmuparser formula engine (src/libs/qmuparser).
// Seamly2D evaluates every formula stored in a pattern/measurement file through this
// parser (VContainer/Calculator -> qmu::QmuParser), so the formula text is untrusted.
//
// Input layout: byte 0 = option flags, the rest = the UTF-8 formula.
//   bit0: enable the bytecode optimizer (on by default in the app)
//   bit1: allow sub-expressions ("a=1, a+2")
//   bit2: use ';' instead of ',' as the argument separator (SetArgSep, the
//         separator the app picks for locales whose decimal mark is ',')
// A fresh parser is built per input, so no state survives between inputs.
#include <cstddef>
#include <cstdint>
#include <exception>

#include <QCoreApplication>
#include <QString>

#include "qmuparser.h"
#include "qmuparsererror.h"
#include "qmutokenparser.h"

static void quietHandler(QtMsgType, const QMessageLogContext &, const QString &) {}

extern "C" int LLVMFuzzerInitialize(int *argc, char ***argv)
{
    static QCoreApplication *app = new QCoreApplication(*argc, *argv);
    (void)app;
    qInstallMessageHandler(quietHandler);
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
    if (size < 1)
    {
        return 0;
    }
    const uint8_t flags = data[0];
    const QString formula = QString::fromUtf8(reinterpret_cast<const char *>(data + 1),
                                              static_cast<qsizetype>(size - 1));

    try
    {
        qmu::QmuParser p;
        qreal a = 1.5;
        qreal b = -2.0;
        p.DefineVar(QStringLiteral("a"), &a);
        p.DefineVar(QStringLiteral("b"), &b);
        p.EnableOptimizer(flags & 1);
        p.setAllowSubexpressions(flags & 2);
        if (flags & 4)
        {
            p.SetArgSep(L';');
        }
        p.SetExpr(formula);
        int n = 0;
        p.Eval(n);
    }
    catch (const qmu::QmuParserError &)
    {
    }
    catch (const std::exception &)
    {
    }

    // The token parser the app uses to translate/inspect user formulas.
    try
    {
        qmu::QmuTokenParser tp(formula, flags & 8, flags & 16);
        (void)tp.GetTokens();
        (void)tp.GetNumbers();
    }
    catch (const qmu::QmuParserError &)
    {
    }
    catch (const std::exception &)
    {
    }
    return 0;
}
