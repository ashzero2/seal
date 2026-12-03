package app.shuin.android.data

import app.shuin.core.ExportedNote
import java.io.OutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** "Export all notes": a zip holding a `Shuin Notes` folder of `.md` files, as on the Mac. */
object NotesExport {
    const val FOLDER = "Shuin Notes"

    fun write(notes: List<ExportedNote>, out: OutputStream) {
        ZipOutputStream(out).use { zip ->
            for (note in notes) {
                zip.putNextEntry(ZipEntry("$FOLDER/${note.fileName}"))
                zip.write(note.body.toByteArray(Charsets.UTF_8))
                zip.closeEntry()
            }
        }
    }
}
