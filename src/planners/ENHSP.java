
package planners;

import com.hstairs.ppmajal.domain.PDDLDomain;
import com.hstairs.ppmajal.extraUtils.Utils;
import com.hstairs.ppmajal.pddl.heuristics.PDDLHeuristic;
import com.hstairs.ppmajal.problem.PDDLProblem;
import com.hstairs.ppmajal.problem.PDDLSearchEngine;
import com.hstairs.ppmajal.problem.PDDLState;
import com.hstairs.ppmajal.search.SearchEngine;
import com.hstairs.ppmajal.search.SearchHeuristic;
import com.hstairs.ppmajal.search.SearchProblem;
import com.hstairs.ppmajal.transition.Transition;
import com.hstairs.ppmajal.transition.TransitionGround;
import java.io.IOException;
import java.io.OutputStream;
import java.io.PrintStream;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.OpenOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.LinkedList;
import java.util.List;
import java.util.logging.Level;
import java.util.logging.Logger;
import org.apache.commons.cli.CommandLine;
import org.apache.commons.cli.DefaultParser;
import org.apache.commons.cli.HelpFormatter;
import org.apache.commons.cli.Options;
import org.apache.commons.cli.ParseException;
import org.apache.commons.lang3.tuple.Pair;

public class ENHSP {
    private String domainFile;
    private String problemFile;
    private String searchEngineString;
    private String hw;
    private String heuristic = "aibr";
    private String gw;
    private boolean saving_json = false;
    private String deltaExecution;
    private float depthLimit;
    private String savePlan;
    private boolean printTrace;
    private String tieBreaking;
    private String planner;
    private String deltaHeuristic;
    private String deltaPlanning;
    private String deltaValidation;
    private boolean helpfulActionsPruning;
    private Integer numSubdomains;
    private PDDLProblem problem;
    private boolean pddlPlus;
    private PDDLDomain domain;
    private PDDLDomain domainHeuristic;
    private PDDLProblem heuristicProblem;
    private long overallStart;
    private boolean copyOfTheProblem;
    private boolean anyTime;
    private long timeOut;
    private boolean aibrPreprocessing;
    private SearchHeuristic h;
    private long overallPlanningTime;
    private float endGValue;
    private boolean helpfulTransitions;
    private boolean internalValidation = false;
    private int planLength;
    private String redundantConstraints;
    private String groundingType;
    private boolean naiveGrounding;
    private boolean stopAfterGrounding;
    private boolean printEvents;
    private boolean sdac;
    private boolean onlyPlan;
    private boolean ignoreMetric;
    private boolean printActions;
    private String inputPlan;
    private PrintStream out;

    public ENHSP(boolean copyProblem) {
        this.copyOfTheProblem = copyProblem;
    }

    public int getPlanLength() {
        return this.planLength;
    }

    public Pair<PDDLDomain, PDDLProblem> parseDomainProblem(String domainFile, String problemFile, String delta, PrintStream out) {
        try {
            PDDLDomain localDomain = new PDDLDomain(domainFile);
            this.pddlPlus = !localDomain.getProcessesSchema().isEmpty() || !localDomain.getEventsSchema().isEmpty();
            out.println("Domain parsed");
            PDDLProblem localProblem = new PDDLProblem(problemFile, localDomain.getConstants(), localDomain.getTypes(), localDomain, out, this.groundingType, this.sdac, this.ignoreMetric, new BigDecimal(this.deltaPlanning), new BigDecimal(this.deltaExecution));
            if (!localDomain.getProcessesSchema().isEmpty()) {
                localProblem.setDeltaTimeVariable(delta);
            }
            out.println("Problem parsed");
            out.println("Grounding..");
            localProblem.prepareForSearch(this.aibrPreprocessing, this.stopAfterGrounding);
            if (this.printActions) {
                System.out.println(localProblem.getTransitions());
            }
            if (this.stopAfterGrounding) {
                System.exit(1);
            }
            return Pair.of(localDomain, localProblem);
        }
        catch (Exception ex) {
            Logger.getLogger(ENHSP.class.getName()).log(Level.SEVERE, null, ex);
            return null;
        }
    }

    public void parsingDomainAndProblem(String[] args) {
        try {
            this.overallStart = System.currentTimeMillis();
            Pair<PDDLDomain, PDDLProblem> res = this.parseDomainProblem(this.domainFile, this.problemFile, this.deltaExecution, System.out);
            this.domain = (PDDLDomain)res.getKey();
            this.problem = (PDDLProblem)res.getRight();
            if (this.pddlPlus) {
                res = this.parseDomainProblem(this.domainFile, this.problemFile, this.deltaHeuristic, new PrintStream(new OutputStream() { public void write(int b) {} }));
                this.domainHeuristic = (PDDLDomain)res.getKey();
                this.heuristicProblem = (PDDLProblem)res.getRight();
                this.copyOfTheProblem = true;
            } else {
                this.heuristicProblem = this.problem;
            }
        }
        catch (Exception ex) {
            ex.printStackTrace();
        }
    }

    public void configurePlanner() {
        if (this.planner != null) {
            this.setPlanner();
        }
    }

    public void planning() {
        try {
            this.printStats();
            this.setHeuristic();
            do {
                LinkedList<Pair<BigDecimal, Object>> sp;
                if ((sp = this.search()) == null) {
                    return;
                }
                this.depthLimit = this.endGValue;
                if (this.anyTime) {
                    System.out.println("NEW COST ==================================================================================>" + this.depthLimit);
                }
                sp = null;
                System.gc();
            } while (this.anyTime);
        }
        catch (Exception ex) {
            Logger.getLogger(ENHSP.class.getName()).log(Level.SEVERE, null, ex);
        }
    }

    public void parseInput(String[] args) {
        Options options = new Options();
        options.addRequiredOption("o", "domain", true, "PDDL domain file");
        options.addRequiredOption("f", "problem", true, "PDDL problem file");
        options.addOption("planner", true, "Fast Preconfgured Planner. For available options look into the code. This overrides all other parameters but domain and problem specs.");
        options.addOption("h", true, "heuristic: options (default is AIBR):\naibr, Additive Interval Based relaxation heuristic\nhadd, Additive version of subgoaling heuristic\nhradd, Additive version of subgoaling heuristic plus redundant constraints\nhmax, Hmax for Numeric Planning\nhrmax, Hmax for Numeric Planning with redundant constraints\nhmrp, heuristic based on MRP extraction\nblcost, goal sensitive heuristic (1 to non goal-states, 0 to goal-states)blind, full blind heuristic (0 to all states)");
        options.addOption("s", true, "allows to select search strategy (default is WAStar):\ngbfs, Greedy Best First Search (f(n) = h(n))\nWAStar, WA* (f(n) = g(n) + h_w*h(n))\nwa_star_4, WA* (f(n) = g(n) + 4*h(n))\n");
        options.addOption("ties", true, "tie-breaking (default is arbitrary): larger_g, smaller_g, arbitrary");
        options.addOption("dp", "delta_planning", true, "planning decision executionDelta: float");
        options.addOption("de", "delta_execuction", true, "planning execution executionDelta: float");
        options.addOption("dh", "delta_heuristic", true, "planning heuristic executionDelta: float");
        options.addOption("dv", "delta_validation", true, "validation executionDelta: float");
        options.addOption("d", "delta", true, "Override other delta_<planning,execuction,validation,heuristic> configurations: float");
        options.addOption("epsilon", true, "epsilon separation: float");
        options.addOption("wh", true, "h-values weight: float");
        options.addOption("sjr", false, "save state space explored in json file");
        options.addOption("ha", "helpful-actions", true, "activate helpful actions pruning");
        options.addOption("pe", "print-events-plan", false, "activate printing of events");
        options.addOption("ht", "helpful-transitions", true, "activate up-to-macro actions");
        options.addOption("sp", true, "Save plan. Argument is filename");
        options.addOption("pt", false, "print state trajectory (Experimental)");
        options.addOption("dap", false, "Disable Aibr Preprocessing");
        options.addOption("red", "redundant_constraints", true, "Choose mechanism for redundant constraints generation among, no, brute and smart. No redundant constraints generation is the default");
        options.addOption("gro", "grounding", true, "Activate grounding via internal mechanism, fd or metricff or internal or naive (default is internal)");
        options.addOption("dl", true, "bound on plan-cost: float (Experimental)");
        options.addOption("k", true, "maximal number of subdomains. This works in combination with haddabs: integer");
        options.addOption("anytime", false, "Run in anytime modality. Incrementally tries to find a lower bound. Does not stop until the user decides so");
        options.addOption("timeout", true, "Timeout for anytime modality");
        options.addOption("stopgro", false, "Stop After Grounding");
        options.addOption("ival", false, "Internal Validation");
        options.addOption("sdac", false, "Activate State Dependent Action Cost (Very Experimental!)");
        options.addOption("onlyplan", false, "Print only the plan without waiting");
        options.addOption("print_actions", false, "Print all actions after grounding");
        options.addOption("tolerance", true, "Numeric tolerance in evaluating numeric conditions. Default is 0.00001");
        options.addOption("inputplan", true, "Insert the name of the file containing the plan to validate. This is to be used with ival activated");
        options.addOption("silent", false, "Activate silent modality");
        DefaultParser parser = new DefaultParser();
        try {
            String temp;
            CommandLine cmd = parser.parse(options, args);
            this.domainFile = cmd.getOptionValue("o");
            this.problemFile = cmd.getOptionValue("f");
            this.planner = cmd.getOptionValue("planner");
            this.heuristic = cmd.getOptionValue("h");
            String optionValue = cmd.getOptionValue("tolerance");
            if (optionValue != null) {
                System.out.println(optionValue);
                Utils.tolerance = Double.parseDouble(optionValue);
            }
            if (this.heuristic == null) {
                this.heuristic = "hadd";
            }
            this.searchEngineString = cmd.getOptionValue("s");
            if (this.searchEngineString == null) {
                this.searchEngineString = "gbfs";
            }
            this.tieBreaking = cmd.getOptionValue("ties");
            this.deltaPlanning = cmd.getOptionValue("dp");
            if (this.deltaPlanning == null) {
                this.deltaPlanning = "1.0";
            }
            this.redundantConstraints = (optionValue = cmd.getOptionValue("red")) == null ? "no" : optionValue;
            optionValue = cmd.getOptionValue("gro");
            this.groundingType = optionValue != null ? optionValue : "internal";
            this.internalValidation = cmd.hasOption("ival");
            this.deltaExecution = cmd.getOptionValue("de");
            if (this.deltaExecution == null) {
                this.deltaExecution = "1.0";
            }
            this.deltaHeuristic = cmd.getOptionValue("dh");
            if (this.deltaHeuristic == null) {
                this.deltaHeuristic = "1.0";
            }
            this.deltaValidation = cmd.getOptionValue("dv");
            if (this.deltaValidation == null) {
                this.deltaValidation = "1";
            }
            this.depthLimit = (temp = cmd.getOptionValue("dl")) != null ? Float.parseFloat(temp) : Float.NaN;
            String timeOutString = cmd.getOptionValue("timeout");
            this.timeOut = timeOutString != null ? Long.parseLong(timeOutString) * 1000L : Long.MAX_VALUE;
            String delta = cmd.getOptionValue("delta");
            if (delta != null) {
                this.deltaHeuristic = delta;
                this.deltaValidation = delta;
                this.deltaPlanning = delta;
                this.deltaExecution = delta;
            }
            this.inputPlan = cmd.getOptionValue("inputplan");
            this.inputPlan = cmd.getOptionValue("inputplan");
            String k = cmd.getOptionValue("k");
            this.numSubdomains = k != null ? Integer.valueOf(Integer.parseInt(k)) : Integer.valueOf(2);
            this.gw = cmd.getOptionValue("wg");
            this.hw = cmd.getOptionValue("wh");
            this.saving_json = cmd.hasOption("sjr");
            this.out = cmd.hasOption("silent") ? new PrintStream(new OutputStream() { public void write(int b) {} }) : System.out;
            this.sdac = cmd.hasOption("sdac");
            this.helpfulActionsPruning = cmd.getOptionValue("ha") != null && "true".equals(cmd.getOptionValue("ha"));
            this.printEvents = cmd.hasOption("pe");
            this.printTrace = cmd.hasOption("pt");
            this.savePlan = cmd.getOptionValue("sp");
            this.onlyPlan = cmd.hasOption("onlyplan");
            this.anyTime = cmd.hasOption("anytime");
            this.aibrPreprocessing = !cmd.hasOption("dap");
            this.stopAfterGrounding = cmd.hasOption("stopgro");
            this.helpfulTransitions = cmd.getOptionValue("ht") != null && "true".equals(cmd.getOptionValue("ht"));
            this.ignoreMetric = cmd.hasOption("im");
            this.printActions = cmd.hasOption("print_actions");
        }
        catch (ParseException exp) {
            System.err.println("Parsing failed.  Reason: " + exp.getMessage());
            HelpFormatter formatter = new HelpFormatter();
            formatter.printHelp("enhsp", options);
            System.exit(-1);
        }
    }

    public PDDLProblem getProblem() {
        return this.problem;
    }

    public void printStats() {
        System.out.println("|A|:" + this.getProblem().getActions().size());
        System.out.println("|P|:" + this.getProblem().getProcessesSet().size());
        System.out.println("|E|:" + this.getProblem().getEventsSet().size());
        if (this.pddlPlus) {
            System.out.println("Delta time heuristic model:" + this.deltaHeuristic);
            System.out.println("Delta time planning model:" + this.deltaPlanning);
            System.out.println("Delta time search-execution model:" + this.deltaExecution);
            System.out.println("Delta time validation model:" + this.deltaValidation);
        }
    }

    private void setPlanner() {
        this.helpfulTransitions = false;
        this.helpfulActionsPruning = false;
        this.tieBreaking = "arbitrary";
        switch (this.planner) {
            case "sat-hmrp": {
                this.heuristic = "hmrp";
                this.searchEngineString = "gbfs";
                this.tieBreaking = "arbitrary";
                break;
            }
            case "sat-hmrph": {
                this.heuristic = "hmrp";
                this.helpfulActionsPruning = true;
                this.searchEngineString = "gbfs";
                this.tieBreaking = "arbitrary";
                break;
            }
            case "sat-hmrphj": {
                this.heuristic = "hmrp";
                this.helpfulActionsPruning = true;
                this.helpfulTransitions = true;
                this.searchEngineString = "gbfs";
                this.tieBreaking = "arbitrary";
                break;
            }
            case "sat-hmrpff": {
                this.heuristic = "hmrp";
                this.helpfulActionsPruning = false;
                this.redundantConstraints = "brute";
                this.helpfulTransitions = false;
                this.searchEngineString = "gbfs";
                this.tieBreaking = "arbitrary";
                break;
            }
            case "sat-hadd": {
                this.heuristic = "hadd";
                this.searchEngineString = "gbfs";
                this.tieBreaking = "smaller_g";
                break;
            }
            case "sat-aibr": {
                this.heuristic = "aibr";
                this.searchEngineString = "WAStar";
                this.tieBreaking = "arbitrary";
                break;
            }
            case "sat-hradd": {
                this.heuristic = "hradd";
                this.searchEngineString = "gbfs";
                this.tieBreaking = "smaller_g";
                break;
            }
            case "opt-hmax": {
                this.heuristic = "hmax";
                this.searchEngineString = "WAStar";
                this.tieBreaking = "larger_g";
                break;
            }
            case "opt-hlm": {
                this.heuristic = "hlm-lp";
                this.searchEngineString = "WAStar";
                this.tieBreaking = "larger_g";
                break;
            }
            case "opt-hlmrd": {
                this.heuristic = "hlm-lp";
                this.redundantConstraints = "brute";
                this.searchEngineString = "WAStar";
                this.tieBreaking = "larger_g";
                break;
            }
            case "opt-hrmax": {
                this.heuristic = "hrmax";
                this.searchEngineString = "WAStar";
                this.tieBreaking = "larger_g";
                break;
            }
            case "opt-blind": {
                this.heuristic = "blind";
                this.searchEngineString = "WAStar";
                this.tieBreaking = "larger_g";
                this.aibrPreprocessing = false;
                break;
            }
            default: {
                System.out.println("! ====== ! Warning: Unknown planner configuration. Going with default: gbfs with hadd ! ====== !");
                this.heuristic = "hadd";
                this.searchEngineString = "gbfs";
                this.tieBreaking = "smaller_g";
            }
        }
    }

    private void setHeuristic() {
        this.h = PDDLHeuristic.getHeuristic((String)this.heuristic, (PDDLProblem)this.heuristicProblem, (String)this.redundantConstraints, (boolean)this.helpfulActionsPruning, (boolean)this.helpfulTransitions);
    }

    private LinkedList<Pair<BigDecimal, Object>> search() throws Exception {
        LinkedList rawPlan = null;
        PDDLSearchEngine searchEngine = new PDDLSearchEngine(this.out, this.problem, this.h);
        Runtime.getRuntime().addShutdownHook(new Thread() {
            @Override
            public void run() {
                if (searchEngine.saveSearchTreeAsJson) {
                    searchEngine.searchSpaceHandle.print_json(getProblem().getPddlFileReference() + ".sp_log");
                }
            }
        });
        searchEngine.saveSearchTreeAsJson = this.saving_json;
        if (this.tieBreaking != null) {
            switch (this.tieBreaking) {
                case "smaller_g": {
                    searchEngine.tbRule = SearchEngine.TieBreaking.LOWERG;
                    break;
                }
                case "larger_g": {
                    searchEngine.tbRule = SearchEngine.TieBreaking.HIGHERG;
                    break;
                }
                default: {
                    System.out.println("Wrong setting for break-ties. Arbitrary tie breaking");
                    break;
                }
            }
        } else {
            this.tieBreaking = "arbitrary";
            searchEngine.tbRule = SearchEngine.TieBreaking.ARBITRARY;
        }
        if (this.hw != null) {
            searchEngine.setWH(Float.parseFloat(this.hw));
            System.out.println("w_h set to be " + this.hw);
        } else {
            searchEngine.setWH(1.0f);
        }
        if (this.depthLimit != Float.NaN) {
            searchEngine.depthLimit = this.depthLimit;
            System.out.println("Setting horizon to:" + this.depthLimit);
        } else {
            searchEngine.depthLimit = Float.POSITIVE_INFINITY;
        }
        if (this.helpfulActionsPruning) {
            System.out.println("Helpful Action Pruning Activated");
        }
        if (this.inputPlan == null) {
            searchEngine.helpfulActionsPruning = this.helpfulActionsPruning;
            if ("WAStar".equals(this.searchEngineString)) {
                System.out.println("Running WA-STAR");
                rawPlan = searchEngine.WAStar((SearchProblem)this.getProblem(), this.timeOut);
            } else if ("wa_star_4".equals(this.searchEngineString)) {
                System.out.println("Running greedy WA-STAR with hw = 4");
                searchEngine.setWH(4.0f);
                rawPlan = searchEngine.WAStar();
            } else if ("gbfs".equals(this.searchEngineString)) {
                System.out.println("Running Greedy Best First Search");
                rawPlan = searchEngine.gbfs((SearchProblem)this.getProblem(), this.timeOut);
            } else if ("gbfs_ha".equals(this.searchEngineString)) {
                System.out.println("Running Greedy Best First Search with Helpful Actions");
                rawPlan = searchEngine.gbfs((SearchProblem)this.getProblem(), this.timeOut);
            } else if ("ida".equals(this.searchEngineString)) {
                System.out.println("Running IDAStar");
                rawPlan = searchEngine.idastar((SearchProblem)this.getProblem(), true);
            } else if ("ucs".equals(this.searchEngineString)) {
                System.out.println("Running Pure Uniform Cost Search");
                rawPlan = searchEngine.UCS((SearchProblem)this.getProblem());
            } else if ("brfs".equals(this.searchEngineString)) {
                System.out.println("Running Pure Breath First Search");
                rawPlan = searchEngine.breathFirstSearch((SearchProblem)this.getProblem());
            } else if ("ehc".equals(this.searchEngineString)) {
                System.out.println("Running Enforced Hill Climbing");
                rawPlan = searchEngine.enforceHillClimbing((SearchProblem)this.getProblem());
            } else if ("dfsbnb".equals(this.searchEngineString)) {
                System.out.println("Running dfsbnb");
                rawPlan = searchEngine.dfsbnb((SearchProblem)this.getProblem(), true);
            } else {
                throw new RuntimeException("Search strategy is not correct");
            }
            this.endGValue = searchEngine.currentG;
        }
        this.overallPlanningTime = System.currentTimeMillis() - this.overallStart;
        boolean valid = true;
        if (this.printTrace) {
            String fileName = this.getProblem().getPddlFileReference() + "_search_" + this.searchEngineString + "_h_" + this.heuristic + "_break_ties_" + this.tieBreaking + ".npt";
            List planToValidate = (rawPlan != null) ? rawPlan : ENHSP.getPlan(this.problem, this.inputPlan);
            valid = this.problem.validate(planToValidate, new BigDecimal(this.deltaExecution), new BigDecimal(this.deltaExecution), fileName);
            System.out.println("Numeric Plan Trace saved to " + fileName);
        } else if (this.internalValidation) {
            Pair<PDDLDomain, PDDLProblem> res = this.parseDomainProblem(this.domainFile, this.problemFile, this.deltaValidation, new PrintStream(new OutputStream() { public void write(int b) {} }));
            PDDLSearchEngine validator = new PDDLSearchEngine((PDDLProblem)res.getRight(), this.h);
            if (this.inputPlan == null) {
                valid = ((PDDLProblem)res.getRight()).validate((List)rawPlan, new BigDecimal(this.deltaExecution), new BigDecimal(this.deltaValidation), "/tmp/temp_trace.pddl");
            } else {
                List<PDDLState> simulate = ((PDDLProblem)res.getRight()).simulate(ENHSP.getPlan(this.problem, this.inputPlan), this.deltaValidation, (PDDLState)this.problem.getInit(), this.problem, true);
                valid = ((PDDLState)simulate.get(simulate.size() - 1)).satisfy(this.problem.getGoals());
                for (PDDLState v : simulate) {
                    System.out.println(v);
                }
            }
            if (valid) {
                System.out.println("Plan is valid");
            } else {
                System.out.println("Plan is not valid");
            }
        }
        this.printInfo(rawPlan, searchEngine);
        return rawPlan;
    }

    private void printInfo(LinkedList<Pair<BigDecimal, Object>> sp, PDDLSearchEngine searchEngine) throws CloneNotSupportedException {
        PDDLState s = (PDDLState)searchEngine.getLastState();
        if (!this.pddlPlus || sp != null) {
            // empty if block
        }
        ArrayList<String> metricsLog = new ArrayList<String>();
        if (sp != null) {
            System.out.println("Problem Solved\n");
            System.out.println("Found Plan:");
            this.printPlan(sp, this.pddlPlus, s, this.savePlan, metricsLog);
            System.out.println("\nPlan-Length:" + sp.size());
            metricsLog.add("\nPlan-Length:" + sp.size());
            this.planLength = sp.size();
        } else {
            System.out.println("Problem unsolvable");
        }
        if (this.pddlPlus && sp != null) {
            System.out.println("Elapsed Time: " + s.time);
            metricsLog.add("Elapsed Time: " + s.time);
        }
        System.out.println("Metric (Search):" + searchEngine.currentG);
        metricsLog.add("Metric (Search):" + searchEngine.currentG);
        System.out.println("Planning Time (msec): " + this.overallPlanningTime);
        metricsLog.add("Planning Time (msec): " + this.overallPlanningTime);
        System.out.println("Heuristic Time (msec): " + searchEngine.getHeuristicCpuTime());
        metricsLog.add("Heuristic Time (msec): " + searchEngine.getHeuristicCpuTime());
        System.out.println("Search Time (msec): " + searchEngine.getOverallSearchTime());
        metricsLog.add("Search Time (msec): " + searchEngine.getOverallSearchTime());
        System.out.println("Expanded Nodes:" + searchEngine.getNodesExpanded());
        metricsLog.add("Expanded Nodes:" + searchEngine.getNodesExpanded());
        System.out.println("States Evaluated:" + searchEngine.getNumberOfEvaluatedStates());
        metricsLog.add("States Evaluated:" + searchEngine.getNumberOfEvaluatedStates());
        System.out.println("Fixed constraint violations during search (zero-crossing):" + searchEngine.constraintsViolations);
        metricsLog.add("Fixed constraint violations during search (zero-crossing):" + searchEngine.constraintsViolations);
        System.out.println("Number of Dead-Ends detected:" + searchEngine.deadEndsDetected);
        metricsLog.add("Number of Dead-Ends detected:" + searchEngine.deadEndsDetected);
        System.out.println("Number of Duplicates detected:" + searchEngine.duplicatesNumber);
        metricsLog.add("Number of Duplicates detected:" + searchEngine.duplicatesNumber);
        
        if (this.savePlan != null && sp != null) {
            try {
                Files.write(Paths.get(this.savePlan, new String[0]), metricsLog, java.nio.file.StandardOpenOption.APPEND);
            } catch (IOException ex) {
                Logger.getLogger(ENHSP.class.getName()).log(Level.SEVERE, null, ex);
            }
        }
        
        if (this.saving_json) {
            searchEngine.searchSpaceHandle.print_json(this.getProblem().getPddlFileReference() + ".sp_log");
        }
    }

    private void printPlan(LinkedList<Pair<BigDecimal, Object>> plan, boolean temporal, PDDLState par, String fileName, ArrayList<String> metricsLog) {
        float i = 0.0f;
        Pair previous = null;
        ArrayList<String> fileContent = new ArrayList<String>();
        boolean startProcess = false;
        int size = plan.size();
        int j = 0;
        for (Pair pair : plan) {
            TransitionGround t;
            ++j;
            if (!temporal) {
                System.out.print(i + ": " + pair.getRight() + "\n");
                if (fileName != null) {
                    t = (TransitionGround)pair.getRight();
                    fileContent.add(t.toString());
                }
                i += 1.0f;
                continue;
            }
            t = (TransitionGround)pair.getRight();
            if (t.getSemantics() == Transition.Semantics.PROCESS) {
                if (!startProcess) {
                    previous = pair;
                    startProcess = true;
                }
                if (j != size || this.onlyPlan) continue;
                String waitStr = previous.getLeft() + ": -----waiting---- [" + par.time + "]";
                System.out.println(waitStr);
                if (fileName != null) fileContent.add(waitStr);
                continue;
            }
            if (t.getSemantics() != Transition.Semantics.EVENT || this.printEvents) {
                if (startProcess) {
                    startProcess = false;
                    if (!this.onlyPlan) {
                        String waitStr = previous.getLeft() + ": -----waiting---- [" + pair.getLeft() + "]";
                        System.out.println(waitStr);
                        if (fileName != null) fileContent.add(waitStr);
                    }
                }
                System.out.print(pair.getLeft() + ": " + pair.getRight() + "\n");
                if (fileName == null) continue;
                fileContent.add(pair.getLeft() + ": " + t.toString());
                continue;
            }
            if (j != size || this.onlyPlan) continue;
            String waitStr = previous.getLeft() + ": -----waiting---- [" + pair.getLeft() + "]";
            System.out.println(waitStr);
            if (fileName != null) fileContent.add(waitStr);
        }
        if (fileName != null) {
            try {
                if (temporal) {
                    fileContent.add(par.time + ": @PlanEND ");
                }
                Files.write(Path.of(fileName, new String[0]), fileContent, new OpenOption[0]);
            }
            catch (IOException ex) {
                Logger.getLogger(ENHSP.class.getName()).log(Level.SEVERE, null, ex);
            }
        }
    }

    private static LinkedList<Pair<BigDecimal, TransitionGround>> getPlan(PDDLProblem problem, String plan) throws IOException {
        Path path = Paths.get(plan, new String[0]);
        LinkedList<Pair<BigDecimal, TransitionGround>> pddlPlan = new LinkedList<Pair<BigDecimal, TransitionGround>>();
        List<String> readAllLines = Files.readAllLines(path, StandardCharsets.UTF_8);
        for (String v : readAllLines) {
            v = v.trim();
            if (v.isEmpty()) {
                continue;
            }
            int colonIndex = v.indexOf(':');
            if (colonIndex == -1) {
                continue;
            }
            String timePart = v.substring(0, colonIndex).trim();
            String actionName = v.substring(colonIndex + 1).trim();
            
            BigDecimal time;
            try {
                time = new BigDecimal(timePart);
            } catch (NumberFormatException e) {
                continue;
            }
            
            if (actionName.contains("-----waiting----")) {
                continue;
            }
            
            TransitionGround pddlAction = problem.getActionsByName(actionName);
            if (pddlAction == null && !actionName.equals("@PlanEND")) {
                throw new RuntimeException("Action " + actionName + " is either not present in the domain or not applicable at time " + time);
            }
            pddlPlan.add(Pair.of(time, pddlAction));
        }
        return pddlPlan;
    }
}
