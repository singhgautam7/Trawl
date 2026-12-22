package com.grs.trawl.channel

import com.grs.trawl.Graph
import com.grs.trawl.browser.GrabRequest
import com.grs.trawl.browser.Grabbed
import com.grs.trawl.browser.Grabber
import com.grs.trawl.browser.ListProblem
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** One search at a time. What it finds stays in memory until the next one. */
class GrabberApiImpl(private val graph: Graph) : GrabberApi {
    private val files = ArrayList<Grabbed>() // guarded by itself
    private var job: Job? = null

    /** Why there is nothing to show, when the start page could not be read. */
    @Volatile private var problem: ListProblem? = null

    override fun start(spec: GrabSpec) {
        val before = job
        before?.cancel()
        job = graph.scope.launch(Dispatchers.IO) {
            before?.join()
            synchronized(files) { files.clear() }
            problem = null
            var last = GrabEvent(0, 0, spec.urls.size.toLong(), true)
            graph.events.publish(last)
            try {
                val core = graph.core()
                val request = GrabRequest(
                    urls = spec.urls, kinds = spec.kinds.map { it.name.lowercase() }.toSet(), depth = spec.depth.toInt().coerceIn(0, 2),
                    sameSite = spec.sameSite, maxFiles = spec.maxFiles.toInt().coerceIn(1, MAX_FILES), maxBytes = spec.maxBytes, filter = spec.filter,
                )
                problem = Grabber(core.clients.client(), core.clients.userAgent(null)).run(
                    request,
                    found = { synchronized(files) { files += it } },
                    progress = {
                        last = GrabEvent(it.files.toLong(), it.pagesRead.toLong(), it.pagesTotal.toLong(), true)
                        graph.events.publish(last)
                    },
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                problem = ListProblem("internal")
            } finally {
                graph.events.publish(GrabEvent(last.files, last.pagesRead, last.pagesTotal, false))
            }
        }
    }

    override fun stop() {
        job?.cancel()
    }

    override suspend fun results(): List<GrabFile> = withContext(Dispatchers.IO) {
        problem?.let { throw FlutterError(it.id, null, it.args) }
        val inList = graph.core().engine.snapshot().map { it.url }.toSet()
        synchronized(files) { files.map { GrabFile(it.url, it.name, FileKind.valueOf(it.kind.uppercase()), it.size, it.url in inList) } }
    }

    private companion object {
        const val MAX_FILES = 2000
    }
}
