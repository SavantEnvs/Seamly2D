// libFuzzer harness for Seamly2D's XML file loaders in src/libs/ifc: the same
// "construct converter from file -> Convert()" step MainWindow/SeamlyMe run on every
// file a user opens. That covers XML parsing (QDomDocument), xerces-c XSD validation
// against the bundled schemas, version detection and every ToV0_x_y upgrade step.
//
// Built three times, selected by FUZZ_KIND:
//   1 = pattern files (.sm2d/.val)            -> VPatternConverter
//   2 = measurement files (.smis/.smms/.vit/.vst): byte 0 bit0 picks
//       IndividualSizeConverter (0) or MultiSizeConverter (1), like the app does by
//       file type; the rest is the file
//   3 = label templates (.xml)                -> VLabelTemplateConverter
//
// State kept across inputs, on purpose: the application object and its settings
// (written once at startup, read-only afterwards; "convert backup" is switched off so
// Convert() never writes backup copies next to the input). Each input is written to
// its own fresh temp file, which is removed afterwards.
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <exception>
#include <unistd.h>

#include <QByteArray>
#include <QDir>
#include <QFile>
#include <QString>

#include "../ifc/exception/vexception.h"
#include "../ifc/xml/individual_size_converter.h"
#include "../ifc/xml/multi_size_converter.h"
#include "../ifc/xml/vlabeltemplateconverter.h"
#include "../ifc/xml/vpatternconverter.h"
#include "../vmisc/vabstractapplication.h"
#include "../vmisc/vsettings.h"

#ifndef FUZZ_KIND
#error "define FUZZ_KIND"
#endif

namespace
{
class FuzzApplication : public VAbstractApplication
{
public:
    FuzzApplication(int &argc, char **argv) : VAbstractApplication(argc, argv) {}
    const VTranslateVars *translateVariables() override { return nullptr; }
    void openSettings() override
    {
        const QString path = QDir(QDir::tempPath()).filePath(
            QStringLiteral("seamly2d-fuzz-%1.conf").arg(::getpid()));
        m_settings = new VSettings(path, QSettings::IniFormat, this);
        m_settings->setConvertBackupEnabled(false);
    }
    bool isAppInGUIMode() const override { return false; }

protected:
    void initTranslateVariables() override {}
};

void quietHandler(QtMsgType, const QMessageLogContext &, const QString &) {}

QString g_tmpTemplate;
} // namespace

static void initSchemaResource()
{
    Q_INIT_RESOURCE(schema);
}

extern "C" int LLVMFuzzerInitialize(int *argc, char ***argv)
{
    // VAbstractApplication is a QApplication; no display is available while fuzzing.
    setenv("QT_QPA_PLATFORM", "offscreen", 0);
    static FuzzApplication *app = new FuzzApplication(*argc, *argv);
    app->openSettings();
    qInstallMessageHandler(quietHandler);
    initSchemaResource();
    const char *t = getenv("TMPDIR");
    g_tmpTemplate = QDir(QString::fromLocal8Bit(t && *t ? t : "/tmp")).filePath(
#if FUZZ_KIND == 1
        QStringLiteral("fuzz-XXXXXX.sm2d")
#elif FUZZ_KIND == 2
        QStringLiteral("fuzz-XXXXXX.smis")
#else
        QStringLiteral("fuzz-XXXXXX.xml")
#endif
    );
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size)
{
#if FUZZ_KIND == 2
    if (size < 1)
    {
        return 0;
    }
    const bool multiSize = data[0] & 1;
    ++data;
    --size;
#endif
    QByteArray tmpl = g_tmpTemplate.toLocal8Bit();
    const int suffixLen = tmpl.size() - tmpl.lastIndexOf('.');
    const int fd = mkstemps(tmpl.data(), suffixLen);
    if (fd < 0)
    {
        abort();
    }
    size_t off = 0;
    while (off < size)
    {
        const ssize_t w = write(fd, data + off, size - off);
        if (w <= 0)
        {
            abort();
        }
        off += static_cast<size_t>(w);
    }
    close(fd);
    const QString path = QString::fromLocal8Bit(tmpl);

    try
    {
#if FUZZ_KIND == 1
        VPatternConverter converter(path);
        (void)converter.Convert();
#elif FUZZ_KIND == 2
        if (multiSize)
        {
            MultiSizeConverter converter(path);
            (void)converter.Convert();
        }
        else
        {
            IndividualSizeConverter converter(path);
            (void)converter.Convert();
        }
#else
        VLabelTemplateConverter converter(path);
        (void)converter.Convert();
#endif
    }
    catch (const VException &)
    {
    }
    catch (const std::exception &)
    {
    }
    QFile::remove(path);
    return 0;
}
