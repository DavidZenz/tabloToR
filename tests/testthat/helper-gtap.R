# Synthetic balanced economy. All goods have positive bilateral trade and
# positive production by every activity, including off-diagonal production.
gtapFixture = function(nRegions = 3L, nGoods = 4L) {
  stopifnot(nRegions >= 3, nGoods >= 4)
  goods = c("chm", "food", "sea", "air", if (nGoods > 4) paste0("g", 5:nGoods))
  regions = c("chn", "pol", "row", if (nRegions > 3) paste0("r", 4:nRegions))
  sets = list(reg = regions, comm = goods, acts = goods, marg = c("sea", "air"),
              endw = c("capital", "land", "mineral"),
              endwt = c("mobile", "sluggish", "fixed"))
  make = function(value, ...) {
    axes = c(...)
    labels = setNames(lapply(axes, function(axis) sets[[axis]]), axes)
    array(value, lengths(labels), labels)
  }
  industry = function(x) make(x, "comm", "acts", "reg")
  sector = function(x) make(x, "comm", "reg")
  activity = function(x) make(x, "acts", "reg")
  trade = function(x) make(x / nRegions, "comm", "reg", "reg")
  region = function(x) make(x, "reg")
  factorUse = make(20, "endw", "acts", "reg")
  output = industry(8 / nGoods + (goods %in% sets$marg))
  for (i in seq_len(nGoods)) output[i, i, ] = output[i, i, ] + 90
  flows = list(
    dver = 12, dpsm = region(1), evos = factorUse, evfb = factorUse,
    evfp = factorUse, maks = output, makb = output, save = region(10 * nGoods),
    vdep = region(2 * nGoods), vxsb = trade(48), vfob = trade(48),
    vcif = trade(50), vmsb = trade(50), vst = make(nGoods, "marg", "reg"),
    vtwr = make(1 / nRegions, "marg", "comm", "reg", "reg"),
    vkb = region(200 * nGoods)
  )
  for (prefix in c("vd", "vm")) for (suffix in c("b", "p")) {
    flows[[paste0(prefix, "f", suffix)]] = industry(20 / nGoods)
    for (use in c("g", "p", "i")) {
      flows[[paste0(prefix, use, suffix)]] = sector(if (use == "p") 18 else 6)
    }
  }
  parameters = list(
    eflg = make(diag(3), "endw", "endwt"), incp = sector(1),
    esbd = sector(2), esbt = activity(0.1), esbc = activity(0.3),
    esbv = activity(1), etrq = activity(-2), esbq = sector(0),
    subp = sector(0.7), esbg = region(1), esbm = sector(4),
    esbs = make(1, "marg"), etre = make(-1, "endw", "reg"),
    rflx = region(0.5), rdlt = 1L
  )
  list(gtapsets = sets, gtapdata = flows, gtapparm = parameters)
}
