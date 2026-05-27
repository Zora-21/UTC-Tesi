import planners.ENHSP;
import java.io.PrintStream;
import java.io.FileOutputStream;
import java.io.File;
import java.io.OutputStream;

public class main {

    public static void main(String[] args) throws Exception {

        // Supporto argomenti da linea di comando: domain problem [outputDir]
        // Se non vengono passati argomenti, usa i valori di default
        String domain;
        String problem;
        String outputDir = ".";

        if (args.length >= 2) {
            domain = args[0];
            problem = args[1];
            if (args.length >= 3) {
                outputDir = args[2];
            }
        } else {
            domain = "segmentation/domain_seg.pddl";
            problem = "segmentation/problem/26noon_seg_pv.pddl";
        }

        File problemFileObj = new File(problem);
        String problemFileName = problemFileObj.getName();
        String problemName = problemFileName;
        int dotIndex = problemFileName.lastIndexOf('.');
        if (dotIndex > 0) {
            problemName = problemFileName.substring(0, dotIndex);
        }

        // Crea la directory di output se non esiste
        File outputDirObj = new File(outputDir);
        if (!outputDirObj.exists()) {
            outputDirObj.mkdirs();
        }

        String planFilePath = outputDir + File.separator + "plan_" + problemName + ".txt";

        // Redirigiamo l'output per salvare piano e metriche in un file .txt
        // pur continuando a stamparli anche a schermo
        PrintStream console = System.out;
        File file = new File(planFilePath);
        PrintStream fileStream = new PrintStream(new FileOutputStream(file));

        PrintStream dualStream = new PrintStream(new OutputStream() {
            @Override
            public void write(int b) {
                console.write(b);
                fileStream.write(b);
            }

            @Override
            public void write(byte[] b, int off, int len) {
                console.write(b, off, len);
                fileStream.write(b, off, len);
            }

            @Override
            public void flush() {
                console.flush();
                fileStream.flush();
            }
        });

        System.setOut(dualStream);

        // Aggiunto l'argomento -sp per salvare il piano formattato pulito
        // Disabilitato Aibr Preprocessing (-dap) per evitare che il solver si blocchi
        String[] a = { "-o", domain, "-f", problem, "-dap", "-sp", planFilePath };

        ENHSP p = new ENHSP(false);
        p.parseInput(a);
        p.configurePlanner();
        p.parsingDomainAndProblem(a);
        p.planning();

        fileStream.close();
    }

}